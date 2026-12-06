# frozen_string_literal: true

require "decidim/telegram/version"
require "decidim/telegram/admin"
require "decidim/telegram/engine"
require "decidim/telegram/admin_engine"

module Decidim
  # This namespace holds the logic of the Telegram module: an
  # organization-level Telegram channel (bot webhook, identity link, group
  # links per participatory space and notifications).
  module Telegram
    # Days a raw inbound update is kept before
    # `Decidim::Telegram::PurgeInboundUpdatesJob` deletes it. Override in an
    # initializer of the host app.
    mattr_accessor :inbound_updates_retention_days, default: 30

    # Update types requested in `setWebhook(allowed_updates:)`.
    mattr_accessor :allowed_updates, default: %w(message callback_query my_chat_member)
  end
end
