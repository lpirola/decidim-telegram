# frozen_string_literal: true

module Decidim
  module Telegram
    # A message the bot posted in a group about a Decidim resource: maps
    # `(bot, chat_id, message_id)` to the resource (GlobalID), so a reply to
    # the message can be turned into a comment on that resource.
    #
    # Also the idempotency claim of the group notifications: one row per
    # group link and resource (unique index), created before the send and
    # completed with the `message_id` returned by Telegram.
    class OutboundMessage < Decidim::Telegram::ApplicationRecord
      self.table_name = "decidim_telegram_outbound_messages"

      belongs_to :bot,
                 foreign_key: "decidim_telegram_bot_id",
                 class_name: "Decidim::Telegram::Bot",
                 inverse_of: :outbound_messages
      belongs_to :chat_link,
                 foreign_key: "decidim_telegram_chat_link_id",
                 class_name: "Decidim::Telegram::ChatLink",
                 optional: true

      validates :chat_id, :resource_gid, presence: true

      scope :sent, -> { where.not(message_id: nil) }

      def self.for_message(bot, chat_id, message_id)
        bot.outbound_messages.find_by(chat_id:, message_id:)
      end

      def resource
        GlobalID::Locator.locate(resource_gid)
      rescue ActiveRecord::RecordNotFound
        nil
      end
    end
  end
end
