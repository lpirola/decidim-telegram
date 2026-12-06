# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Calls `getMe` with the bot token and checks that it answers for the
      # configured username. Read-only: nothing is stored.
      class TestBotConnection < Decidim::Command
        def initialize(bot)
          @bot = bot
        end

        def call
          me = bot.client.get_me
          username = me["username"].to_s

          return broadcast(:invalid, I18n.t("decidim.telegram.admin.bots.username_mismatch", username:)) unless username.casecmp?(bot.username)

          broadcast(:ok, username)
        rescue Decidim::Telegram::TelegramClient::Error, ArgumentError => e
          broadcast(:invalid, e.message)
        end

        private

        attr_reader :bot
      end
    end
  end
end
