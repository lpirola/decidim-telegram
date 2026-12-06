# frozen_string_literal: true

module Decidim
  module Telegram
    # Link between a Telegram user and a Decidim user, per bot (so per
    # organization: one bot per organization).
    #
    # A Telegram user has at most one account per bot, and a Decidim user at
    # most one Telegram account per bot (unique indexes back both rules).
    #
    # `actionable?` is the single gate every chat action must check before
    # acting on behalf of the linked user.
    class Account < Decidim::Telegram::ApplicationRecord
      self.table_name = "decidim_telegram_accounts"

      USERNAME_MAX_LENGTH = 64

      belongs_to :bot,
                 foreign_key: "decidim_telegram_bot_id",
                 class_name: "Decidim::Telegram::Bot",
                 inverse_of: :accounts
      belongs_to :user,
                 foreign_key: "decidim_user_id",
                 class_name: "Decidim::User"

      validates :telegram_user_id, presence: true, uniqueness: { scope: :decidim_telegram_bot_id }
      validates :decidim_user_id, uniqueness: { scope: :decidim_telegram_bot_id }
      validate :user_in_bot_organization

      # Whether a Decidim user may link a Telegram account or act through it:
      # not blocked, not deleted, e-mail confirmed and current terms of
      # service accepted.
      def self.user_actionable?(user)
        user.is_a?(Decidim::User) &&
          !user.blocked? &&
          !user.deleted? &&
          user.confirmed? &&
          user.tos_accepted?
      end

      # The account of `telegram_user_id` at `bot`, or nil.
      def self.for_telegram_user(bot, telegram_user_id)
        return if bot.nil? || telegram_user_id.blank?

        bot.accounts.find_by(telegram_user_id:)
      end

      # Whether the linked user can act through Telegram right now. Checked
      # again on every action: the user may have been blocked, deleted or
      # may need to accept new terms after linking.
      def actionable?
        user.present? &&
          user.decidim_organization_id == bot.decidim_organization_id &&
          self.class.user_actionable?(user)
      end

      # "@username", or nil when the Telegram user has no username.
      def display_username
        username.present? ? "@#{username}" : nil
      end

      def username=(value)
        super(value.to_s.delete_prefix("@").first(USERNAME_MAX_LENGTH).presence)
      end

      private

      def user_in_bot_organization
        return if user.nil? || bot.nil?
        return if user.decidim_organization_id == bot.decidim_organization_id

        errors.add(:user, :invalid)
      end
    end
  end
end
