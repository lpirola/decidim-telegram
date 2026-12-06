# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::Handlers::Start do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:user) { create(:user, :confirmed, organization:) }
  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/#{fixture_name}").read) }
  let(:fixture_name) { "private_start_with_payload.json" }
  let(:inbound_update) { create(:telegram_inbound_update, bot:, payload:, update_id: payload["update_id"]) }
  let(:router) { Decidim::Telegram::UpdateRouter.new(inbound_update) }
  let!(:send_message) do
    stub_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage")
      .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def with_text(text)
    payload["message"]["text"] = text
    payload
  end

  def replied_with(text)
    a_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage").with do |request|
      body = JSON.parse(request.body)
      body["chat_id"] == payload.dig("message", "chat", "id") && body["text"].include?(text) && !body.has_key?("parse_mode")
    end
  end

  it "is registered in the router" do
    expect(Decidim::Telegram::UpdateRouter.handlers[:start]).to eq(described_class)
  end

  it "handles /start in a private chat" do
    expect(described_class.handles?(router.context)).to be(true)
  end

  it "handles /start@<this bot> <token>" do
    with_text("/start@#{bot.username} abc")

    expect(described_class.handles?(router.context)).to be(true)
  end

  it "does not handle /start addressed to another bot" do
    with_text("/start@another_bot abc")

    expect(described_class.handles?(router.context)).to be(false)
  end

  context "with /start <token> in a group" do
    let(:fixture_name) { "group_start_with_payload.json" }

    it "is not handled (group links are another handler)" do
      expect(described_class.handles?(router.context)).to be(false)
    end
  end

  it "does not handle other messages" do
    with_text("Olá")

    expect(described_class.handles?(router.context)).to be(false)
  end

  it "links with a valid token" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last
    with_text("/start #{raw_token}")

    perform_enqueued_jobs { router.call }

    expect(Decidim::Telegram::Account.find_by(bot:, telegram_user_id: payload.dig("message", "from", "id")).user).to eq(user)
    expect(replied_with("linked to the Decidim user #{user.nickname}")).to have_been_made.once
  end

  # A forwarded `/start <token>` would link the chat of whoever forwarded
  # someone else's link (login CSRF): it is not taken at all.
  it "ignores a forwarded /start <token>" do
    record, raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:)
    with_text("/start #{raw_token}")
    payload["message"]["forward_origin"] = { "type" => "hidden_user", "sender_user_name" => "Someone", "date" => 1_764_849_000 }

    expect(described_class.handles?(router.context)).to be(false)
    perform_enqueued_jobs { router.call }

    expect(Decidim::Telegram::Account.count).to eq(0)
    expect(record.reload.consumed_at).to be_nil
    expect(send_message).not_to have_been_requested
  end

  it "ignores a /start forwarded with the legacy forward_from/forward_date fields" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last
    with_text("/start #{raw_token}")
    payload["message"]["forward_from"] = { "id" => 1, "is_bot" => false, "first_name" => "Someone" }
    payload["message"]["forward_date"] = 1_764_849_000

    expect(described_class.handles?(router.context)).to be(false)
  end

  it "explains how to link on a bare /start" do
    with_text("/start")

    perform_enqueued_jobs { router.call }

    expect(replied_with("To link your Telegram to your Decidim account")).to have_been_made.once
    expect(replied_with("/telegram/account")).to have_been_made.once
  end

  it "rejects an unknown token" do
    perform_enqueued_jobs { router.call }

    expect(Decidim::Telegram::Account.count).to eq(0)
    expect(replied_with("This link is not valid.")).to have_been_made.once
  end

  it "does not reply when the bot is paused" do
    bot.update!(status: "paused")
    with_text("/start")

    perform_enqueued_jobs { router.call }

    expect(send_message).not_to have_been_requested
  end
end
