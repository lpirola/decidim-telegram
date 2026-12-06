# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `/perfil` (or `/profile`) in a private chat: shows the linked Decidim
      # nickname and profile URL, or how to link.
      class Profile < Base
        COMMANDS = %w(perfil profile).freeze

        def call
          return reply("profile.not_linked", account_url:) if account.nil?
          return reply("not_allowed", account_url:) unless account.actionable?

          reply("profile.linked", nickname: account.user.nickname, profile_url: profile_url(account.user))
        end
      end
    end
  end
end
