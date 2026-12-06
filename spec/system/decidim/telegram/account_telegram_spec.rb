# frozen_string_literal: true

require "spec_helper"

describe "User manages the Telegram link of their account", driver: :rack_test do
  let(:organization) { create(:organization) }
  let!(:bot) { create(:telegram_bot, organization:) }
  let(:user) { create(:user, :confirmed, organization:) }

  before do
    switch_to_host(organization.host)
  end

  context "when signed in" do
    before { login_as user, scope: :user }

    it "generates the deep link from the account menu" do
      visit decidim.account_path
      click_on "Telegram"

      expect(page).to have_content("Your account is not linked to Telegram.")
      click_on "Connect Telegram"

      link = find_by_id("telegram-deep-link")[:href]
      expect(link).to match(%r{\Ahttps://t\.me/#{bot.username}\?start=[A-Za-z0-9_-]{32}\z})
      expect(page).to have_content("expires in 15 minutes")
    end

    it "shows the linked @username and unlinks" do
      create(:telegram_account, bot:, user:, username: "maria_teste")

      visit decidim.telegram_account_path

      expect(page).to have_css("#telegram-account-username", text: "@maria_teste")
      expect(page).to have_no_button("Connect Telegram")

      click_on "Unlink Telegram"

      expect(page).to have_content("Your Telegram account was unlinked.")
      expect(page).to have_content("Your account is not linked to Telegram.")
      expect(Decidim::Telegram::Account.where(user:)).to be_empty
    end

    it "escapes the username" do
      create(:telegram_account, bot:, user:, username: "<script>alert(1)</script>")

      visit decidim.telegram_account_path

      expect(page).to have_css("#telegram-account-username", text: "@<script>alert(1)</script>")
      expect(page.html).not_to include("<script>alert(1)</script>")
      expect(page.html).to include("@&lt;script&gt;alert(1)&lt;/script&gt;")
    end

    it "does not show the username on the public profile" do
      create(:telegram_account, bot:, user:, username: "maria_teste")

      visit decidim.profile_path(user.nickname)

      expect(page).to have_no_content("maria_teste")
    end
  end

  context "when signed out" do
    it "asks to sign in" do
      visit decidim.telegram_account_path

      expect(page).to have_current_path(%r{/users/sign_in})
    end
  end
end
