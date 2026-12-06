# frozen_string_literal: true

require "spec_helper"

# `.ai/security.md`, Required Tests: every CSRF-protected action or form of
# the gem rejects a request without a valid authenticity token (422) and has
# no side effect. The protection is inherited from Decidim's controllers; the
# test environment switches it off, so it is switched on here.
#
# Each example is tagged `csrf: "controller#action"`. The "coverage" example
# reads the gem's routes and fails when a non-GET action of a session
# controller has no tagged example (or a tag names no route), so a new
# action cannot ship without its CSRF case.
describe "CSRF protection of the Telegram forms" do
  # Non-GET actions of the gem as "controller#action", split into
  # [session controllers (CSRF-protected), the rest (`ActionController::API`)].
  def self.non_get_actions
    routes = Decidim::Telegram::AdminEngine.routes.routes.to_a + Decidim::Core::Engine.routes.routes.to_a
    actions = routes.filter_map do |route|
      controller, action = route.defaults.values_at(:controller, :action)
      next unless controller.to_s.start_with?("decidim/telegram/")
      next if (route.verb.to_s.split("|") - %w(GET HEAD)).empty?

      ["#{controller}##{action}", "#{controller}_controller".camelize.constantize]
    end
    actions.uniq.partition { |(_, klass)| klass <= ActionController::Base }.map { |list| list.map(&:first).sort }
  end

  let(:organization) { create(:organization) }
  let(:headers) { { "HOST" => organization.host } }

  around do |example|
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  describe "user account" do
    let(:user) { create(:user, :confirmed, organization:) }
    let!(:bot) { create(:telegram_bot, organization:) }

    before { login_as user, scope: :user }

    it "rejects generating a link token", csrf: "decidim/telegram/account#link" do
      expect do
        post("/#{I18n.locale}/telegram/account/link", headers:)
      end.not_to change(Decidim::Telegram::LinkToken, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "rejects unlinking", csrf: "decidim/telegram/account#destroy" do
      create(:telegram_account, bot:, user:)

      expect do
        delete("/#{I18n.locale}/telegram/account", headers:)
      end.not_to change(Decidim::Telegram::Account, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "bot admin" do
    let(:user) { create(:user, :admin, :confirmed, organization:) }
    let(:base) { "/#{I18n.locale}/admin/telegram/bots" }
    let!(:telegram_api) { stub_request(:any, %r{\Ahttps://api\.telegram\.org/}) }

    before { login_as user, scope: :user }

    # 422 without touching the bot, the admin log nor the Telegram API.
    def expect_rejected(bot, &)
      expect(&).not_to(change { [bot.reload.attributes, Decidim::ActionLog.count] })

      expect(response).to have_http_status(:unprocessable_content)
      expect(telegram_api).not_to have_been_requested
    end

    it "rejects creating a bot", csrf: "decidim/telegram/admin/bots#create" do
      expect do
        post(base, params: { bot: { username: "city_bot", token: "123456:AAH-valid_token" } }, headers:)
      end.not_to change(Decidim::Telegram::Bot, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "rejects editing the bot", csrf: "decidim/telegram/admin/bots#update" do
      bot = create(:telegram_bot, organization:)

      expect_rejected(bot) do
        patch("#{base}/#{bot.id}", params: { bot: { username: "someone_elses_bot", token: "999:AAnew" } }, headers:)
      end
    end

    it "rejects testing the connection (no call to Telegram)", csrf: "decidim/telegram/admin/bots#test_connection" do
      bot = create(:telegram_bot, organization:)

      expect_rejected(bot) { post("#{base}/#{bot.id}/test_connection", headers:) }
    end

    it "rejects registering the webhook (no call to Telegram, nothing stored)", csrf: "decidim/telegram/admin/bots#register_webhook" do
      bot = create(:telegram_bot, :draft, organization:)

      expect_rejected(bot) { post("#{base}/#{bot.id}/register_webhook", headers:) }
    end

    it "rejects pausing the bot", csrf: "decidim/telegram/admin/bots#pause" do
      bot = create(:telegram_bot, organization:)

      expect_rejected(bot) { post("#{base}/#{bot.id}/pause", headers:) }
      expect(bot.reload).to be_active
    end

    it "rejects resuming the bot (nothing re-enqueued)", csrf: "decidim/telegram/admin/bots#resume" do
      bot = create(:telegram_bot, :paused, organization:)
      create(:telegram_inbound_update, bot:)

      expect_rejected(bot) { post("#{base}/#{bot.id}/resume", headers:) }
      expect(bot.reload).to be_paused
      expect(Decidim::Telegram::ProcessInboundUpdateJob).not_to have_been_enqueued
    end
  end

  describe "space groups admin" do
    let(:user) { create(:user, :admin, :confirmed, organization:) }
    let!(:bot) { create(:telegram_bot, organization:) }
    let(:space) { create(:participatory_process, organization:) }
    let(:base) { "/#{I18n.locale}/admin/telegram/spaces/participatory_processes/#{space.slug}/chat_links" }
    let!(:link) { create(:telegram_chat_link, bot:, participatory_space: space) }

    before { login_as user, scope: :user }

    it "rejects generating a group link token", csrf: "decidim/telegram/admin/chat_links#generate_link" do
      expect do
        post("#{base}/generate_link", headers:)
      end.not_to change(Decidim::Telegram::GroupLinkToken, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "rejects switching notifications", csrf: "decidim/telegram/admin/chat_links#update" do
      patch("#{base}/#{link.id}", params: { chat_link: { notify_meetings: "false" } }, headers:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(link.reload.notify_meetings).to be(true)
    end

    it "rejects unlinking a group", csrf: "decidim/telegram/admin/chat_links#destroy" do
      expect do
        delete("#{base}/#{link.id}", headers:)
      end.not_to change(Decidim::Telegram::ChatLink, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "coverage" do
    it "has one CSRF example for every non-GET action of the gem's session controllers" do
      protected_actions, other_actions = self.class.non_get_actions
      top_group = self.class.parent_groups.last
      covered = top_group.descendants.flat_map(&:examples).filter_map { |example| example.metadata[:csrf] }

      # The webhook is the only non-session controller: it authenticates by
      # the Telegram secret header and has no CSRF surface.
      expect(other_actions).to eq(["decidim/telegram/webhooks#receive"])
      # Guards the route reading itself (11 actions when this was written).
      expect(protected_actions.size).to be >= 11
      expect(covered.sort).to eq(protected_actions)
    end
  end
end
