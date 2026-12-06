# frozen_string_literal: true

module Decidim
  module Telegram
    module AdminLog
      # Renders the admin log entries of `Decidim::Telegram::Bot`. Bots are
      # not versioned, so there is no diff: credentials never reach the log.
      class BotPresenter < Decidim::Log::BasePresenter
        ACTIONS = %w(create update register_webhook pause resume).freeze

        private

        def action_string
          return super unless ACTIONS.include?(action.to_s)

          "decidim.telegram.admin_log.bot.#{action}"
        end

        def has_diff?
          false
        end
      end
    end
  end
end
