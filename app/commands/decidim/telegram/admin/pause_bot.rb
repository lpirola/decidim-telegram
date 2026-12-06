# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Pauses an active bot: the webhook keeps answering 200 but stores
      # nothing, and stored updates are not processed.
      class PauseBot < Decidim::Command
        def initialize(bot, current_user)
          @bot = bot
          @current_user = current_user
        end

        def call
          return broadcast(:invalid) unless bot.active?

          Decidim.traceability.perform_action!(:pause, bot, current_user) do
            bot.update!(status: "paused")
            bot
          end

          broadcast(:ok, bot)
        end

        private

        attr_reader :bot, :current_user
      end
    end
  end
end
