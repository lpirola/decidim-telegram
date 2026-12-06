# frozen_string_literal: true

module Decidim
  module Telegram
    # Processes one stored update through `Decidim::Telegram::UpdateRouter`.
    #
    # Runs at most once per update: the row is locked and `processed_at` is
    # checked inside the lock, so a duplicate job (or two workers) never
    # route the same update twice. Updates of a bot that is not active stay
    # unprocessed; `Admin::ResumeBot` enqueues them again. A processed update
    # keeps only its `update_id`.
    class ProcessInboundUpdateJob < Decidim::ApplicationJob
      queue_as :default

      def perform(inbound_update_id)
        inbound_update = Decidim::Telegram::InboundUpdate.find_by(id: inbound_update_id)
        return if inbound_update.nil? || inbound_update.processed?

        inbound_update.with_lock do
          next if inbound_update.processed?
          next unless inbound_update.bot.active?

          Decidim::Telegram::UpdateRouter.new(inbound_update).call
          # LGPD minimization: once processed only the `update_id` is needed
          # (idempotency is the unique index on it), not names nor texts.
          inbound_update.update!(processed_at: Time.current, payload: { "update_id" => inbound_update.update_id })
        end
      end
    end
  end
end
