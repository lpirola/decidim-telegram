# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # Base class of the handlers of group (and supergroup) chats. Unlike
      # `Base`, commands are taken only from a human in a GROUP chat; a
      # mention, when present, must be this bot's.
      class GroupBase < Base
        def self.parse_command(context)
          return unless from_human_in_group_chat?(context)

          text = context.text
          match = COMMAND_FORMAT.match(text.strip) if text.is_a?(String)
          return if match.nil?
          return if match[:mention].present? && !match[:mention].casecmp?(context.bot.username.to_s)

          { name: match[:name].downcase, args: match[:args].to_s.strip }
        end

        def self.from_human_in_group_chat?(context)
          return false unless context.update_type == "message" && ChatLink.group_chat?(context.chat)
          return false if forwarded?(context)

          from = context.from
          from.is_a?(Hash) && from["id"].present? && from["is_bot"] != true
        end

        private

        # Group messages use the organization language: the group is shared.
        def reply_locale
          available = I18n.available_locales.map(&:to_s)
          available.include?(organization.default_locale.to_s) ? organization.default_locale : I18n.default_locale
        end
      end
    end
  end
end
