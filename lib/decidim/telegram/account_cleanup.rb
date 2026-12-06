# frozen_string_literal: true

module Decidim
  module Telegram
    # LGPD: when a participant deletes their Decidim account, the link to
    # their Telegram account (Telegram user id and username) and their
    # pending link tokens go too.
    #
    # Subscribes to `decidim.destroy_account:after`, published by the core
    # `Decidim::DestroyAccount` command (payload with `user_id`) after its
    # transaction committed.
    module AccountCleanup
      EVENT = "decidim.destroy_account:after"

      def self.subscribe!
        ActiveSupport::Notifications.subscribe(EVENT) do |_event_name, data|
          cleanup(data[:user_id])
        end
      end

      # Must never raise: the account is already deleted when it runs.
      def self.cleanup(user_id)
        return if user_id.blank?

        ActiveRecord::Base.transaction do
          Decidim::Telegram::Account.where(decidim_user_id: user_id).delete_all
          Decidim::Telegram::LinkToken.where(decidim_user_id: user_id).delete_all
          Decidim::Telegram::GroupLinkToken.where(decidim_user_id: user_id).delete_all
        end
      rescue StandardError => e
        Rails.logger.error("[decidim-telegram] could not delete the Telegram data of a deleted account: #{e.class}")
        nil
      end
    end
  end
end
