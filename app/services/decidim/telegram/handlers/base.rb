# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # Base class of the private-chat command handlers registered in
      # `Decidim::Telegram::UpdateRouter` (see `UpdateRouter` for the
      # handler contract).
      #
      # Subclasses declare `COMMANDS` (names without the slash). A command is
      # handled only when it comes from a human in a PRIVATE chat and, when
      # it carries `@botname`, the name is this bot's.
      class Base
        COMMAND_FORMAT = %r{\A/(?<name>[A-Za-z0-9_]+)(?:@(?<mention>[A-Za-z0-9_]+))?(?:\s+(?<args>.*))?\z}m
        COMMANDS = [].freeze

        def self.handles?(context)
          command = parse_command(context)
          command.present? && self::COMMANDS.include?(command[:name])
        end

        def self.parse_command(context)
          return unless from_human_in_private_chat?(context)

          text = context.text
          match = COMMAND_FORMAT.match(text.strip) if text.is_a?(String)
          return if match.nil?
          return if match[:mention].present? && !match[:mention].casecmp?(context.bot.username.to_s)

          { name: match[:name].downcase, args: match[:args].to_s.strip }
        end

        def self.from_human_in_private_chat?(context)
          return false unless context.update_type == "message" && context.private_chat?
          return false if forwarded?(context)

          from = context.from
          from.is_a?(Hash) && from["id"].present? && from["is_bot"] != true
        end

        # A forwarded message arrives as a normal `message` whose `from` is
        # the forwarder: taking a forwarded `/start <token>` would link the
        # chat of whoever forwarded someone else's link.
        FORWARD_KEYS = %w(forward_origin forward_from forward_from_chat forward_sender_name forward_date).freeze

        def self.forwarded?(context)
          message = context.message
          message.is_a?(Hash) && FORWARD_KEYS.any? { |key| message.has_key?(key) }
        end

        def initialize(context)
          @context = context
        end

        private

        attr_reader :context

        def bot
          context.bot
        end

        def organization
          bot.organization
        end

        def args
          self.class.parse_command(context)&.fetch(:args).to_s
        end

        def telegram_user_id
          context.from["id"]
        end

        def account
          @account ||= Account.for_telegram_user(bot, telegram_user_id)
        end

        # Sends `key` (under `decidim.telegram.bot`) to the chat as plain
        # text (no parse_mode, so user content cannot inject markup). The
        # message is sent by `SendMessageJob` after the current transaction
        # commits, which also retries on rate limits (429).
        def reply(key, **)
          text = I18n.with_locale(reply_locale) { I18n.t(key, scope: "decidim.telegram.bot", **) }
          SendMessageJob.perform_later(bot.id, context.chat["id"], text)
          text
        end

        def reply_locale
          available = I18n.available_locales.map(&:to_s)
          [account&.user&.locale, organization.default_locale].find { |locale| available.include?(locale.to_s) } || I18n.default_locale
        end

        def url_helpers
          Decidim::Core::Engine.routes.url_helpers
        end

        def account_url
          url_helpers.telegram_account_url(host: organization.host, locale: reply_locale)
        end

        def profile_url(user)
          url_helpers.profile_url(user.nickname, host: organization.host, locale: reply_locale)
        end
      end
    end
  end
end
