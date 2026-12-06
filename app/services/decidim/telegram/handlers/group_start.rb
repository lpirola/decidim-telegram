# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `/start <token>` (or `/start@<bot> <token>`) in a group or supergroup,
      # sent by Telegram when someone adds the bot through the
      # `?startgroup=<token>` deep link generated in the space admin. Links
      # the group to the space of the token and confirms in the group.
      #
      # A private `/start <token>` is the identity link (`Start`), which only
      # looks up identity link tokens: a group token there is refused and not
      # consumed.
      class GroupStart < GroupBase
        include Decidim::TranslatableAttributes

        COMMANDS = %w(start).freeze

        def self.handles?(context)
          super && parse_command(context)[:args].present?
        end

        def call
          LinkGroup.call(bot:, raw_token: args, chat: context.chat) do
            on(:ok) { |chat_link| linked(chat_link) }
            on(:invalid) { |reason| reply("group_start.errors.#{reason}") }
          end
        end

        private

        def linked(chat_link)
          space_title = I18n.with_locale(reply_locale) { translated_attribute(chat_link.participatory_space.title, organization) }
          reply("group_start.linked", space: space_title)
        end
      end
    end
  end
end
