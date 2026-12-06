# frozen_string_literal: true

module Decidim
  module Telegram
    # Routes a stored Telegram update to the first registered handler that
    # accepts it.
    #
    # Extension point for the handlers of later tasks (identity link, group
    # link, buttons, ...): a handler is a class that responds to
    #
    #   .handles?(context) # => Boolean
    #   .new(context).call
    #
    # and is registered once, e.g. from an engine initializer:
    #
    #   Decidim::Telegram::UpdateRouter.register(:start, Decidim::Telegram::Handlers::Start)
    #
    # Handlers are tried in registration order; registering an existing name
    # replaces it (safe on code reload). With no handler the update is
    # ignored. The `context` (see `Context`) gives the bot, the update type
    # and the usual parts of the payload.
    class UpdateRouter
      # Update types delivered by Telegram, in the order they are looked up.
      UPDATE_TYPES = %w(
        message edited_message channel_post edited_channel_post callback_query
        my_chat_member chat_member inline_query chosen_inline_result
      ).freeze

      Context = Struct.new(:inbound_update, :bot, :update_type, :payload, keyword_init: true) do
        def update
          payload[update_type] || {}
        end

        # Message of the update (for a callback query, the message that
        # carried the button).
        def message
          update_type == "callback_query" ? update["message"] : update
        end

        def chat
          message.is_a?(Hash) ? message["chat"] : update["chat"]
        end

        def from
          update["from"]
        end

        def text
          message.is_a?(Hash) ? message["text"] : nil
        end

        def private_chat?
          chat.is_a?(Hash) && chat["type"] == "private"
        end
      end

      class << self
        def handlers
          @handlers ||= {}
        end

        def register(name, handler)
          handlers[name.to_sym] = handler
        end

        def unregister(name)
          handlers.delete(name.to_sym)
        end
      end

      def initialize(inbound_update)
        @inbound_update = inbound_update
      end

      # Returns the handler result, or nil when no handler took the update.
      def call
        handler = self.class.handlers.values.find { |candidate| candidate.handles?(context) }
        return if handler.nil?

        handler.new(context).call
      end

      def context
        @context ||= Context.new(
          inbound_update:,
          bot: inbound_update.bot,
          update_type: UPDATE_TYPES.find { |type| payload.has_key?(type) },
          payload:
        )
      end

      private

      attr_reader :inbound_update

      def payload
        inbound_update.payload || {}
      end
    end
  end
end
