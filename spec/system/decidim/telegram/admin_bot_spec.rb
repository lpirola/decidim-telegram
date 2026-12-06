# frozen_string_literal: true

require "spec_helper"

describe "Admin configures the Telegram bot", driver: :rack_test do
  let(:organization) { create(:organization) }
  let(:admin) { create(:user, :admin, :confirmed, organization:) }
  let(:token) { "123456:AAH-system_token" }
  let(:api) { "https://api.telegram.org/bot#{token}" }

  before do
    switch_to_host(organization.host)
  end

  context "when the user is an organization admin" do
    before do
      login_as admin, scope: :user
    end

    it "creates the bot, tests the connection and registers the webhook" do
      visit decidim_admin.root_path
      expect(page).to have_link("Telegram", href: "/#{I18n.locale}/admin/telegram/bots")

      visit decidim_admin_telegram.bots_path
      click_on "New bot"
      fill_in "Bot username", with: "@city_bot"
      fill_in "Bot token", with: token
      click_on "Save"

      expect(page).to have_content("Telegram bot created")
      expect(page).to have_content("@city_bot")
      expect(page).to have_content("Draft")
      expect(page).to have_no_content(token)

      stub_request(:post, "#{api}/getMe")
        .to_return(status: 200, body: { ok: true, result: { id: 1, is_bot: true, username: "city_bot" } }.to_json)
      click_on "Test connection"
      expect(page).to have_content("Connection OK, Telegram answered as @city_bot.")

      bot = Decidim::Telegram::Bot.find_by!(organization:)
      set_webhook = stub_request(:post, "#{api}/setWebhook")
                    .with { |request| JSON.parse(request.body).values_at("url", "secret_token").all?(&:present?) }
                    .to_return(status: 200, body: { ok: true, result: true }.to_json)
      click_on "Register webhook"

      expect(page).to have_content("Webhook registered at Telegram. The bot is active.")
      expect(page).to have_content("Active")
      bot.reload
      expect(
        a_request(:post, "#{api}/setWebhook").with(
          body: hash_including(
            "url" => "https://#{organization.host}/telegram/webhooks/#{bot.id}",
            "secret_token" => bot.webhook_secret
          )
        )
      ).to have_been_made.once
      expect(set_webhook).to have_been_requested
      expect(page).to have_no_content(bot.webhook_secret)

      click_on "Pause"
      expect(page).to have_content("Telegram bot paused")
      expect(bot.reload).to be_paused

      click_on "Resume"
      expect(page).to have_content("Telegram bot resumed")
      expect(bot.reload).to be_active
    end
  end

  context "when the user is not an admin" do
    let!(:bot) { create(:telegram_bot, organization:) }

    before do
      login_as create(:user, :confirmed, organization:), scope: :user
    end

    it "cannot reach the Telegram admin" do
      visit decidim_admin_telegram.bots_path

      expect(page).to have_no_content("@#{bot.username}")
      expect(page).to have_no_button("Register webhook")
    end
  end

  context "when the user is an admin of another organization" do
    let!(:bot) { create(:telegram_bot, organization:) }

    before do
      login_as create(:user, :admin, :confirmed, organization: create(:organization)), scope: :user
    end

    it "cannot reach the Telegram admin of this organization" do
      visit decidim_admin_telegram.bots_path

      expect(page).to have_no_content("@#{bot.username}")
      expect(page).to have_no_button("Register webhook")
    end
  end
end
