# frozen_string_literal: true

module Decidim
  module Telegram
    # Links the Telegram user that sent `/start <token>` to the Decidim user
    # that generated the token.
    #
    # Broadcasts `:ok` with the new `Account`, or `:invalid` with a reason:
    # `:invalid_token` (malformed, tampered or unknown), `:wrong_organization`
    # (token of another bot/organization), `:used`, `:expired`,
    # `:user_not_allowed` (blocked, deleted, unconfirmed or without the
    # current terms of service), `:already_linked`, `:telegram_linked_to_other`
    # or `:user_linked_to_other`.
    #
    # The token is consumed with a conditional UPDATE in the same transaction
    # that creates the account, so it is used at most once and a failed link
    # does not burn it.
    class LinkAccount < Decidim::Command
      EVENT_NAME = "decidim.events.telegram.account_linked"

      def initialize(bot:, raw_token:, telegram_user:)
        @bot = bot
        @raw_token = raw_token
        @telegram_user = telegram_user || {}
      end

      def call
        reason = rejection_reason
        return broadcast(:invalid, reason) if reason

        account = link!
        return broadcast(:invalid, account) if account.is_a?(Symbol)

        notify(account)
        broadcast(:ok, account)
      end

      private

      attr_reader :bot, :raw_token, :telegram_user

      def token
        @token ||= LinkToken.lookup(raw_token)
      end

      def telegram_user_id
        telegram_user["id"]
      end

      # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      def rejection_reason
        return :invalid_token if token.nil? || telegram_user_id.blank?
        return :wrong_organization if token.decidim_telegram_bot_id != bot.id
        return :wrong_organization if token.user.decidim_organization_id != bot.decidim_organization_id
        return :used if token.consumed?
        return :expired if token.expired?
        return :user_not_allowed unless Account.user_actionable?(token.user)

        existing = Account.for_telegram_user(bot, telegram_user_id)
        return (existing.decidim_user_id == token.decidim_user_id ? :already_linked : :telegram_linked_to_other) if existing
        return :user_linked_to_other if bot.accounts.exists?(user: token.user)

        nil
      end
      # rubocop:enable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity

      # Returns the created account, or a reason Symbol when the token was
      # consumed concurrently / expired meanwhile or the account clashes
      # with one created concurrently.
      def link!
        ActiveRecord::Base.transaction(requires_new: true) do
          next(token.reload.expired? ? :expired : :used) unless token.consume!

          Account.create!(
            bot:,
            user: token.user,
            telegram_user_id:,
            username: telegram_user["username"]
          )
        end
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        :telegram_linked_to_other
      end

      # No Telegram data (username, name, ids) in the event: the core event
      # jobs log their arguments (`extra` included) and the notification
      # stores `extra` in the database. The notification links to the
      # account page, which shows the @username to the signed-in user only.
      def notify(account)
        Decidim::EventsManager.publish(
          event: EVENT_NAME,
          event_class: Decidim::Telegram::AccountLinkedEvent,
          resource: account.user,
          affected_users: [account.user]
        )
      end
    end
  end
end
