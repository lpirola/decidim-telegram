# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `/desvincular` (or `/unlink`) in a private chat: removes the link of
      # this Telegram user. Allowed even for a user that cannot act anymore
      # (blocked, ...): unlinking only deletes data.
      class Unlink < Base
        COMMANDS = %w(desvincular unlink).freeze

        def call
          return reply("unlink.not_linked", account_url:) if account.nil?

          account.destroy!
          @account = nil
          reply("unlink.unlinked", account_url:)
        end
      end
    end
  end
end
