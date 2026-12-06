# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Registers the webhook of the bot at Telegram with a freshly generated
      # secret (`setWebhook(url:, secret_token:)`), stores the secret and
      # activates a draft bot. The secret is stored only after Telegram
      # accepted it; updates that arrive in between are refused (401) and
      # redelivered by Telegram. Before that, `getMe` must answer for the
      # configured username.
      class RegisterBotWebhook < Decidim::Command
        def initialize(bot, current_user)
          @bot = bot
          @current_user = current_user
        end

        def call
          # The deep links (and so the link tokens) go to `bot.username`: a
          # username that is not the token's bot would send them to someone
          # else's bot. Refuse to activate until they match.
          username = bot.client.get_me["username"].to_s
          return broadcast(:invalid, I18n.t("decidim.telegram.admin.bots.username_mismatch", username:)) unless username.casecmp?(bot.username.to_s)

          secret = Decidim::Telegram::Bot.generate_webhook_secret
          bot.client.set_webhook(url: webhook_url, secret_token: secret, allowed_updates: Decidim::Telegram.allowed_updates)

          Decidim.traceability.perform_action!(:register_webhook, bot, current_user) do
            bot.update!(webhook_secret: secret, webhook_registered_at: Time.current, status: bot.paused? ? "paused" : "active")
            bot
          end

          broadcast(:ok, bot)
        rescue Decidim::Telegram::TelegramClient::Error, ArgumentError => e
          broadcast(:invalid, e.message)
        end

        private

        attr_reader :bot, :current_user

        def webhook_url
          Decidim::Core::Engine.routes.url_helpers.telegram_webhook_url(
            bot_id: bot.id,
            host: bot.organization.host,
            protocol: "https"
          )
        end
      end
    end
  end
end
