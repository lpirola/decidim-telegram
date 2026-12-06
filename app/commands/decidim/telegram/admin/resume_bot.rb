# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Resumes a paused bot and enqueues again the updates stored before the
      # pause that were not processed yet (the job re-checks the status, so
      # this is safe).
      class ResumeBot < Decidim::Command
        def initialize(bot, current_user)
          @bot = bot
          @current_user = current_user
        end

        def call
          return broadcast(:invalid) unless bot.paused?

          Decidim.traceability.perform_action!(:resume, bot, current_user) do
            bot.update!(status: "active")
            bot
          end

          bot.inbound_updates.unprocessed.find_each do |inbound_update|
            Decidim::Telegram::ProcessInboundUpdateJob.perform_later(inbound_update.id)
          end

          broadcast(:ok, bot)
        end

        private

        attr_reader :bot, :current_user
      end
    end
  end
end
