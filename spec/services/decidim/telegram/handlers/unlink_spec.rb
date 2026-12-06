# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::Handlers::Unlink do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/private_unlink_command.json").read) }
  let(:telegram_user_id) { payload.dig("message", "from", "id") }
  let(:inbound_update) { create(:telegram_inbound_update, bot:, payload:, update_id: payload["update_id"]) }
  let(:router) { Decidim::Telegram::UpdateRouter.new(inbound_update) }

  before do
    stub_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage")
      .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def replied_with(text)
    a_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage").with do |request|
      body = JSON.parse(request.body)
      body["chat_id"] == telegram_user_id && body["text"].include?(text)
    end
  end

  it "is registered in the router and handles /desvincular" do
    expect(Decidim::Telegram::UpdateRouter.handlers[:unlink]).to eq(described_class)
    expect(described_class.handles?(router.context)).to be(true)
  end

  it "unlinks only this Telegram user at this bot" do
    create(:telegram_account, bot:, telegram_user_id:)
    other_org_account = create(:telegram_account, telegram_user_id:)

    expect { perform_enqueued_jobs { router.call } }.to change(Decidim::Telegram::Account, :count).by(-1)

    expect(Decidim::Telegram::Account.exists?(other_org_account.id)).to be(true)
    expect(replied_with("Your Telegram was unlinked")).to have_been_made.once
  end

  it "answers when there is nothing to unlink" do
    perform_enqueued_jobs { router.call }

    expect(replied_with("is not linked to a Decidim account")).to have_been_made.once
  end
end
