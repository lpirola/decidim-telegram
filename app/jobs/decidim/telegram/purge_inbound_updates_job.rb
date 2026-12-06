# frozen_string_literal: true

module Decidim
  module Telegram
    # Deletes stored raw updates older than `days` (LGPD: raw payloads carry
    # Telegram ids and names and are kept only for idempotency/debugging),
    # and the identity and group link tokens that can no longer be used
    # (expired; a consumed token expires 15 minutes after its creation too).
    # It also deletes the Telegram accounts and tokens of deleted Decidim
    # users: a safety net for `AccountCleanup`, which logs and swallows its
    # errors. Returns the number of deleted updates.
    class PurgeInboundUpdatesJob < Decidim::ApplicationJob
      queue_as :default

      def perform(days = Decidim::Telegram.inbound_updates_retention_days)
        days = Integer(days)
        raise ArgumentError, "days must be positive" unless days.positive?

        now = Time.current
        Decidim::Telegram::LinkToken.where(expires_at: ..now).delete_all
        Decidim::Telegram::GroupLinkToken.where(expires_at: ..now).delete_all
        purge_deleted_users_data
        Decidim::Telegram::InboundUpdate.created_before(days.days.ago).delete_all
      end

      private

      def purge_deleted_users_data
        deleted_users = Decidim::User.where.not(deleted_at: nil).select(:id)

        [Decidim::Telegram::Account, Decidim::Telegram::LinkToken, Decidim::Telegram::GroupLinkToken].each do |model|
          model.where(decidim_user_id: deleted_users).delete_all
        end
      end
    end
  end
end
