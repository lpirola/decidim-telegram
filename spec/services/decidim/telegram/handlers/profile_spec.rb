# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::Handlers::Profile do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/private_profile_command.json").read) }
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

  it "is registered in the router and handles /perfil" do
    expect(Decidim::Telegram::UpdateRouter.handlers[:profile]).to eq(described_class)
    expect(described_class.handles?(router.context)).to be(true)
  end

  context "when linked" do
    let!(:account) { create(:telegram_account, bot:, telegram_user_id:) }

    it "shows the nickname and the profile URL" do
      perform_enqueued_jobs { router.call }

      expect(replied_with("linked to the Decidim user #{account.user.nickname}")).to have_been_made.once
      expect(replied_with("/profiles/#{account.user.nickname}")).to have_been_made.once
    end

    it "does not show the profile of a blocked user and asks to sign in on the web" do
      account.user.update!(blocked: true, blocked_at: Time.current)

      perform_enqueued_jobs { router.call }

      expect(replied_with("cannot act through Telegram right now")).to have_been_made.once
      expect(replied_with(account.user.nickname)).not_to have_been_made
    end
  end

  context "when the account belongs to another organization's bot" do
    it "answers as not linked" do
      create(:telegram_account, telegram_user_id:)

      perform_enqueued_jobs { router.call }

      expect(replied_with("is not linked to a Decidim account")).to have_been_made.once
    end
  end

  context "when not linked" do
    it "explains how to link" do
      perform_enqueued_jobs { router.call }

      expect(replied_with("is not linked to a Decidim account")).to have_been_made.once
      expect(replied_with("/telegram/account")).to have_been_made.once
    end
  end
end
