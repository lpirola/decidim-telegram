# frozen_string_literal: true

module Decidim
  module Telegram
    # Posts a new meeting or debate to the Telegram groups linked to its
    # participatory space (`ChatLink.active_for_space`, with the meetings or
    # debates notifications switched on).
    #
    # Visibility is checked again here, with the resource reloaded: the
    # resource is published and not hidden, a meeting is not private (even
    # if transparent), and its component and space are published and the
    # space is not private. Anything else posts nothing.
    #
    # One message per group and resource: an `OutboundMessage` row is
    # claimed (unique index) before each send and completed with the
    # returned `message_id`. On HTTP 429 the claim of the group being sent
    # is dropped and the whole job is re-enqueued after exactly
    # `retry_after`; groups that already got the message are skipped then.
    # A 400 with `migrate_to_chat_id` (the group became a supergroup) moves
    # the link to the new chat id and sends again once.
    class NotifyGroupsJob < Decidim::ApplicationJob
      queue_as :default

      MAX_ATTEMPTS = 10

      rescue_from TelegramClient::RateLimitedError do |error|
        if executions < MAX_ATTEMPTS
          retry_job(wait: [error.retry_after.to_i, 1].max.seconds)
        else
          Rails.logger.warn("[decidim-telegram] group notification dropped after #{executions} rate-limited attempts (#{arguments.first})")
        end
      end

      retry_on TelegramClient::NetworkError, wait: :polynomially_longer, attempts: 5

      def perform(resource_gid)
        resource = locate(resource_gid)
        return if resource.nil? || !notifiable?(resource)

        kind = GroupNotificationMessage.kind_for(resource)
        gid = resource.to_global_id.to_s

        ChatLink.active_for_space(resource.participatory_space, kind:).includes(:bot).find_each do |chat_link|
          deliver(chat_link, resource, gid)
        end
      end

      private

      def locate(resource_gid)
        resource = GlobalID::Locator.locate(resource_gid)
        resource if GroupNotificationMessage.kind_for(resource)
      rescue ActiveRecord::RecordNotFound
        nil
      end

      def notifiable?(resource)
        return false if resource.respond_to?(:published?) && !resource.published?
        return false if resource.hidden? || resource.try(:deleted_at).present?
        return false if resource.try(:private_meeting?)

        visible_component?(resource.component)
      end

      # Component and space published (not trashed), space not private.
      def visible_component?(component)
        return false unless component&.published? && component.try(:deleted_at).blank?

        space = component.participatory_space
        space.published? && space.visible? && space.try(:deleted_at).blank?
      end

      def deliver(chat_link, resource, gid, migrated: false)
        bot = chat_link.bot
        # `chat_id` is read now: it changes when the group becomes a supergroup.
        claim = OutboundMessage.create!(bot:, chat_link:, chat_id: chat_link.chat_id, resource_gid: gid)
        message = GroupNotificationMessage.new(resource, bot)

        begin
          result = bot.client.send_message(chat_id: claim.chat_id, text: message.text, parse_mode: "HTML", reply_markup: message.reply_markup)
        rescue TelegramClient::RateLimitedError, TelegramClient::NetworkError
          claim.destroy!
          raise
        rescue TelegramClient::ApiError => e
          claim.destroy!
          # The group became a supergroup before the bot processed the
          # migration message: move the link and send again, once.
          return deliver(chat_link.reload, resource, gid, migrated: true) if !migrated && ChatLink.migrate_chat(bot, claim.chat_id, e.migrate_to_chat_id)

          Rails.logger.warn("[decidim-telegram] group notification failed (chat link #{chat_link.id}): #{e.error_code}")
          return
        end

        claim.update!(message_id: result["message_id"])
      rescue ActiveRecord::RecordNotUnique
        # Already sent (or being sent) to this group.
        nil
      end
    end
  end
end
