# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # A group upgraded to a supergroup gets a new chat id. Telegram sends a
      # service message with `migrate_to_chat_id` in the old group and one
      # with `migrate_from_chat_id` in the new supergroup; either moves the
      # existing link to the new id (same record, no new link). The second one
      # finds nothing left at the old id and does nothing.
      class ChatMigration
        def self.handles?(context)
          return false unless context.update_type == "message"

          message = context.message
          message.is_a?(Hash) && (message["migrate_to_chat_id"].present? || message["migrate_from_chat_id"].present?)
        end

        def initialize(context)
          @context = context
        end

        def call
          old_id, new_id = chat_ids
          ChatLink.migrate_chat(bot, old_id, new_id)
        end

        private

        def bot
          @context.bot
        end

        def chat_ids
          message = @context.message
          chat_id = @context.chat&.dig("id")
          if message["migrate_to_chat_id"].present?
            [chat_id, message["migrate_to_chat_id"]]
          else
            [message["migrate_from_chat_id"], chat_id]
          end
        end
      end
    end
  end
end
