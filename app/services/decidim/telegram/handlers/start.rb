# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `/start [token]` in a private chat. With the token of the identity
      # link deep link, links the Telegram user to the Decidim user that
      # generated it; without a token, explains how to link.
      #
      # `/start <token>` in a group is a group link (another handler).
      class Start < Base
        COMMANDS = %w(start).freeze

        # `/start ml_<meeting_id>` is the meeting link (`Handlers::MeetingLink`),
        # whatever the registration order. A link token (32 chars) never has
        # that shape.
        def self.handles?(context)
          super && !Decidim::Telegram::MeetingLink.payload?(parse_command(context)[:args])
        end

        def call
          return welcome if args.blank?

          LinkAccount.call(bot:, raw_token: args, telegram_user: context.from) do
            on(:ok) { |account| linked(account) }
            on(:invalid) { |reason| rejected(reason) }
          end
        end

        private

        def welcome
          return reply("start.welcome_linked", nickname: account.user.nickname) if account&.actionable?

          reply("start.welcome", account_url:)
        end

        def linked(account)
          @account = account
          reply("start.linked", nickname: account.user.nickname, profile_url: profile_url(account.user))
        end

        def rejected(reason)
          reply("start.errors.#{reason}", account_url:)
        end
      end
    end
  end
end
