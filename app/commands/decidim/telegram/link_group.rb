# frozen_string_literal: true

module Decidim
  module Telegram
    # Links the group where `/start <token>` was sent to the participatory
    # space of the `GroupLinkToken`.
    #
    # Broadcasts `:ok` with the `ChatLink` (created, or the existing link of
    # the group reactivated), or `:invalid` with a reason: `:invalid_token`
    # (malformed, tampered, unknown, or an identity link token),
    # `:wrong_organization` (token of another bot/organization), `:used`,
    # `:expired` or `:linked_to_other_space` (the group is actively linked to
    # another space: unlink it there first).
    #
    # The token is consumed with a conditional UPDATE in the same transaction
    # that writes the link, so it is used at most once and a failed link does
    # not burn it.
    class LinkGroup < Decidim::Command
      def initialize(bot:, raw_token:, chat:)
        @bot = bot
        @raw_token = raw_token
        @chat = chat || {}
      end

      def call
        reason = rejection_reason
        return broadcast(:invalid, reason) if reason

        chat_link = link!
        return broadcast(:invalid, chat_link) if chat_link.is_a?(Symbol)

        broadcast(:ok, chat_link)
      end

      private

      attr_reader :bot, :raw_token, :chat

      def token
        @token ||= GroupLinkToken.lookup(raw_token)
      end

      def chat_id
        chat["id"]
      end

      def existing_link
        ChatLink.for_chat(bot, chat_id)
      end

      def rejection_reason
        return :invalid_token if token.nil? || !ChatLink.group_chat?(chat)
        return :wrong_organization if token.decidim_telegram_bot_id != bot.id
        return :wrong_organization if token.participatory_space.decidim_organization_id != bot.decidim_organization_id
        return :used if token.consumed?
        return :expired if token.expired?
        return :linked_to_other_space if linked_to_other_space?(existing_link)

        nil
      end

      def linked_to_other_space?(link)
        link.present? && link.active? && link.participatory_space != token.participatory_space
      end

      # Returns the link, or a reason Symbol when the token was consumed
      # concurrently / expired meanwhile or the group was linked concurrently.
      def link!
        ActiveRecord::Base.transaction(requires_new: true) do
          # Lock and check the group's link BEFORE consuming the token: an
          # early `next` commits the transaction, so a group linked to
          # another space meanwhile must not burn the token.
          link = bot.chat_links.lock.find_by(chat_id:)
          next(:linked_to_other_space) if linked_to_other_space?(link)
          next(token.reload.expired? ? :expired : :used) unless token.consume!

          link ||= bot.chat_links.build(chat_id:)
          reset_notifications(link) if link.participatory_space != token.participatory_space
          link.update!(participatory_space: token.participatory_space, chat_title: chat["title"].to_s.truncate(255), active: true)
          link
        end
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        :linked_to_other_space
      end

      # A group moved to another space starts with the default notifications.
      def reset_notifications(link)
        link.notify_meetings = true
        link.notify_debates = true
      end
    end
  end
end
