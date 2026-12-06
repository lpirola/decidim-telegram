# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `my_chat_member` where the bot became `left` or `kicked` in a group:
      # deactivates the group link. The link is kept (inactive), so adding the
      # bot back with a new token reactivates it.
      class BotRemoved
        REMOVED_STATUSES = %w(left kicked).freeze

        def self.handles?(context)
          return false unless context.update_type == "my_chat_member"

          status = context.update.dig("new_chat_member", "status")
          REMOVED_STATUSES.include?(status) && context.chat.is_a?(Hash) && context.chat["id"].present?
        end

        def initialize(context)
          @context = context
        end

        def call
          link = ChatLink.for_chat(@context.bot, @context.chat["id"])
          return if link.nil? || !link.active?

          link.update!(active: false)
          link
        end
      end
    end
  end
end
