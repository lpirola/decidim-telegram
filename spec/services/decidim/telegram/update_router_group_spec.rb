# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::UpdateRouter do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, organization:, title: { en: "Budget 2027" }) }
  let(:admin) { create(:user, :admin, :confirmed, organization:) }
  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/#{fixture_name}").read) }
  let(:fixture_name) { "group_start_with_payload.json" }
  let(:inbound_update) { create(:telegram_inbound_update, bot:, payload:, update_id: payload["update_id"]) }
  let(:router) { described_class.new(inbound_update) }
  let(:group_chat_id) { payload.dig("message", "chat", "id") }
  let!(:send_message) do
    stub_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage")
      .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def generate_token(for_space: space, by: admin, at: bot)
    Decidim::Telegram::GroupLinkToken.generate!(user: by, bot: at, participatory_space: for_space)
  end

  def with_text(text)
    payload["message"]["text"] = text
    payload
  end

  def replied_with(text, chat_id: group_chat_id)
    a_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage").with do |request|
      body = JSON.parse(request.body)
      body["chat_id"] == chat_id && body["text"].include?(text) && !body.has_key?("parse_mode")
    end
  end

  def route
    perform_enqueued_jobs { router.call }
  end

  it "registers the group handlers" do
    expect(described_class.handlers).to include(
      group_start: Decidim::Telegram::Handlers::GroupStart,
      bot_removed: Decidim::Telegram::Handlers::BotRemoved,
      chat_migration: Decidim::Telegram::Handlers::ChatMigration
    )
  end

  describe "/start <token> in a group" do
    let(:raw_token) { generate_token.last }

    it "links the group to the space of the token and confirms in the group" do
      record, raw = generate_token
      with_text("/start@#{bot.username} #{raw}")

      expect { route }.to change(Decidim::Telegram::ChatLink, :count).by(1)

      link = Decidim::Telegram::ChatLink.last
      expect(link).to have_attributes(
        bot:, chat_id: group_chat_id, chat_title: "Grupo do Processo Teste",
        participatory_space: space, active: true, notify_meetings: true, notify_debates: true
      )
      expect(record.reload).to be_consumed
      expect(replied_with("This group is linked to \"Budget 2027\"")).to have_been_made.once
    end

    it "accepts /start <token> without the bot mention" do
      with_text("/start #{raw_token}")

      expect { route }.to change(Decidim::Telegram::ChatLink, :count).by(1)
    end

    it "accepts it in a basic group too" do
      payload["message"]["chat"]["type"] = "group"
      with_text("/start #{raw_token}")

      expect { route }.to change(Decidim::Telegram::ChatLink, :count).by(1)
    end

    it "ignores /start addressed to another bot" do
      with_text("/start@another_bot #{raw_token}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(send_message).not_to have_been_requested
    end

    it "reactivates the inactive link of the group instead of creating another" do
      link = create(:telegram_chat_link, :inactive, bot:, participatory_space: space, chat_id: group_chat_id, notify_debates: false)
      with_text("/start #{raw_token}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(link.reload).to have_attributes(active: true, participatory_space: space, notify_debates: false)
    end

    it "moves an inactive link of another space to the new space with the default notifications" do
      other_space = create(:participatory_process, organization:)
      link = create(:telegram_chat_link, :inactive, bot:, participatory_space: other_space, chat_id: group_chat_id, notify_debates: false)
      with_text("/start #{raw_token}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(link.reload).to have_attributes(active: true, participatory_space: space, notify_debates: true)
    end

    it "refuses a group actively linked to another space and keeps the token" do
      other_space = create(:participatory_process, organization:)
      link = create(:telegram_chat_link, bot:, participatory_space: other_space, chat_id: group_chat_id)
      record, raw = generate_token
      with_text("/start #{raw}")

      route

      expect(link.reload.participatory_space).to eq(other_space)
      expect(record.reload).not_to be_consumed
      expect(replied_with("already linked to another space")).to have_been_made.once
    end

    it "keeps the token when the group gets linked to another space between the check and the link (race)" do
      other_space = create(:participatory_process, organization:)
      link = create(:telegram_chat_link, bot:, participatory_space: other_space, chat_id: group_chat_id)
      record, raw = generate_token
      # The pre-check does not see the link yet (it was created concurrently).
      allow(Decidim::Telegram::ChatLink).to receive(:for_chat).and_return(nil)

      result = nil
      Decidim::Telegram::LinkGroup.call(bot:, raw_token: raw, chat: payload.dig("message", "chat")) do
        on(:ok) { result = :ok }
        on(:invalid) { |reason| result = reason }
      end

      expect(result).to eq(:linked_to_other_space)
      expect(link.reload.participatory_space).to eq(other_space)
      expect(record.reload).not_to be_consumed
    end

    it "ignores a forwarded /start <token> (the forwarder is not the admin who generated it)" do
      record, raw = generate_token
      with_text("/start #{raw}")
      payload["message"]["forward_origin"] = { "type" => "user", "date" => 1_764_849_000, "sender_user" => { "id" => 1, "is_bot" => false, "first_name" => "Admin" } }
      payload["message"]["forward_date"] = 1_764_849_000

      expect(Decidim::Telegram::Handlers::GroupStart.handles?(router.context)).to be(false)
      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(record.reload).not_to be_consumed
      expect(send_message).not_to have_been_requested
    end

    it "does not link with a reused token" do
      record, raw = generate_token
      record.consume!
      with_text("/start #{raw}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(replied_with("This link was already used.")).to have_been_made.once
    end

    it "links only once when the same token arrives in two groups" do
      _record, raw = generate_token
      with_text("/start #{raw}")
      route

      second_payload = payload.deep_dup
      second_payload["update_id"] += 1
      second_payload["message"]["chat"]["id"] = -1_009_000_000_999
      second = create(:telegram_inbound_update, bot:, payload: second_payload, update_id: second_payload["update_id"])

      expect { perform_enqueued_jobs { described_class.new(second).call } }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(Decidim::Telegram::ChatLink.where(chat_id: -1_009_000_000_999)).to be_empty
    end

    it "does not link with an expired token" do
      record, raw = generate_token
      record.update!(expires_at: 1.minute.ago)
      with_text("/start #{raw}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(record.reload).not_to be_consumed
      expect(replied_with("This link has expired.")).to have_been_made.once
    end

    it "does not link with a token of another organization" do
      other_organization = create(:organization)
      other_bot = create(:telegram_bot, organization: other_organization)
      other_space = create(:participatory_process, organization: other_organization)
      other_admin = create(:user, :admin, :confirmed, organization: other_organization)
      record, raw = generate_token(for_space: other_space, by: other_admin, at: other_bot)
      with_text("/start #{raw}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(record.reload).not_to be_consumed
      expect(replied_with("This link does not belong to this bot.")).to have_been_made.once
    end

    it "links to the space of the token only (another space of the organization keeps no link)" do
      other_space = create(:participatory_process, organization:)
      _record, raw = generate_token(for_space: other_space)
      with_text("/start #{raw}")

      route

      expect(Decidim::Telegram::ChatLink.for_space(space)).to be_empty
      expect(Decidim::Telegram::ChatLink.for_space(other_space).count).to eq(1)
    end

    it "does not link with an identity link token" do
      user = create(:user, :confirmed, organization:)
      identity_token, raw = Decidim::Telegram::LinkToken.generate!(user:, bot:)
      with_text("/start #{raw}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(identity_token.reload).not_to be_consumed
      expect(Decidim::Telegram::Account.count).to eq(0)
      expect(replied_with("This link is not valid for linking a group.")).to have_been_made.once
    end

    it "does not link with a tampered token" do
      with_text("/start #{raw_token.reverse}")

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
    end
  end

  describe "the group token in a private chat" do
    let(:fixture_name) { "private_start_with_payload.json" }
    let(:private_chat_id) { payload.dig("message", "chat", "id") }

    it "is refused: no group link, no account and the token stays unused" do
      record, raw = generate_token
      with_text("/start #{raw}")

      expect(Decidim::Telegram::Handlers::GroupStart.handles?(router.context)).to be(false)
      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)

      expect(record.reload).not_to be_consumed
      expect(Decidim::Telegram::Account.count).to eq(0)
      expect(replied_with("This link is not valid.", chat_id: private_chat_id)).to have_been_made.once
    end
  end

  describe "my_chat_member: the bot is removed from the group" do
    let(:fixture_name) { "my_chat_member_bot_removed.json" }
    let(:group_chat_id) { payload.dig("my_chat_member", "chat", "id") }
    let!(:link) { create(:telegram_chat_link, bot:, participatory_space: space, chat_id: group_chat_id) }

    it "deactivates the link when the bot left" do
      route

      expect(link.reload).not_to be_active
      expect(Decidim::Telegram::ChatLink.active_for_space(space)).to be_empty
    end

    it "deactivates the link when the bot was kicked" do
      payload["my_chat_member"]["new_chat_member"]["status"] = "kicked"

      route

      expect(link.reload).not_to be_active
    end

    it "keeps the link when the bot is still a member" do
      payload["my_chat_member"]["new_chat_member"]["status"] = "administrator"

      route

      expect(link.reload).to be_active
    end

    it "does not touch the link of the same chat id at another bot" do
      other_bot = create(:telegram_bot)
      other_link = create(:telegram_chat_link, bot: other_bot, chat_id: group_chat_id)

      route

      expect(other_link.reload).to be_active
    end
  end

  describe "migrate_to_chat_id: the group became a supergroup" do
    let(:fixture_name) { "group_migrate_to_chat_id.json" }
    let(:old_chat_id) { payload.dig("message", "chat", "id") }
    let(:new_chat_id) { payload.dig("message", "migrate_to_chat_id") }
    let!(:link) { create(:telegram_chat_link, bot:, participatory_space: space, chat_id: old_chat_id) }

    it "moves the same link to the new chat id without creating another" do
      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)

      expect(link.reload.chat_id).to eq(new_chat_id)
      expect(Decidim::Telegram::ChatLink.active_for_space(space)).to contain_exactly(link)
    end

    it "is idempotent with the migrate_from_chat_id message of the new supergroup" do
      route

      from_payload = {
        "update_id" => payload["update_id"] + 1,
        "message" => {
          "message_id" => 1,
          "chat" => { "id" => new_chat_id, "title" => "Grupo do Processo Teste", "type" => "supergroup" },
          "date" => 1_764_849_901,
          "migrate_from_chat_id" => old_chat_id
        }
      }
      second = create(:telegram_inbound_update, bot:, payload: from_payload, update_id: from_payload["update_id"])

      expect { described_class.new(second).call }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(link.reload.chat_id).to eq(new_chat_id)
    end

    it "moves the link with the migrate_from_chat_id message alone" do
      from_payload = {
        "update_id" => payload["update_id"] + 1,
        "message" => {
          "message_id" => 1,
          "chat" => { "id" => new_chat_id, "type" => "supergroup" },
          "date" => 1_764_849_901,
          "migrate_from_chat_id" => old_chat_id
        }
      }
      update = create(:telegram_inbound_update, bot:, payload: from_payload, update_id: from_payload["update_id"])

      expect { described_class.new(update).call }.not_to change(Decidim::Telegram::ChatLink, :count)
      expect(link.reload.chat_id).to eq(new_chat_id)
    end

    it "does nothing for a group without link" do
      link.destroy!

      expect { route }.not_to change(Decidim::Telegram::ChatLink, :count)
    end
  end

  describe "ChatLink.active_for_space (API for the notifications)" do
    let(:fixture_name) { "group_start_with_payload.json" }

    it "returns the active links of the space at the active bot, filtered by kind" do
      meetings_only = create(:telegram_chat_link, bot:, participatory_space: space, notify_debates: false)
      debates_only = create(:telegram_chat_link, bot:, participatory_space: space, notify_meetings: false)
      create(:telegram_chat_link, :inactive, bot:, participatory_space: space)
      create(:telegram_chat_link, bot:, participatory_space: create(:participatory_process, organization:))

      expect(Decidim::Telegram::ChatLink.active_for_space(space)).to contain_exactly(meetings_only, debates_only)
      expect(Decidim::Telegram::ChatLink.active_for_space(space, kind: :meetings)).to contain_exactly(meetings_only)
      expect(Decidim::Telegram::ChatLink.active_for_space(space, kind: :debates)).to contain_exactly(debates_only)

      bot.update!(status: "paused")
      expect(Decidim::Telegram::ChatLink.active_for_space(space)).to be_empty
    end
  end
end
