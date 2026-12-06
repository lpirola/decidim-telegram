# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Updates the bot. A blank token keeps the stored one. A new token or
      # a new username means another bot at Telegram (the deep links are
      # built from the username): the bot goes back to `draft` and its
      # webhook has to be registered again, which checks token and username
      # together with `getMe` (`RegisterBotWebhook`).
      class UpdateBot < Decidim::Command
        def initialize(form, bot)
          @form = form
          @bot = bot
        end

        def call
          return broadcast(:invalid) if form.invalid?

          Decidim.traceability.perform_action!(:update, bot, form.current_user) do
            bot.update!(attributes)
            bot
          end

          broadcast(:ok, bot)
        end

        private

        attr_reader :form, :bot

        def attributes
          attrs = { username: form.username }
          attrs[:token] = form.token if token_changed?
          return attrs unless token_changed? || username_changed?

          attrs.merge(webhook_secret: nil, webhook_registered_at: nil, status: "draft")
        end

        def token_changed?
          form.token.present? && form.token != bot.token
        end

        # Telegram usernames are case-insensitive.
        def username_changed?
          !form.username.to_s.casecmp?(bot.username.to_s)
        end
      end
    end
  end
end
