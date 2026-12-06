# frozen_string_literal: true

module Decidim
  module Telegram
    # Notifies a user that a Telegram account was linked to their Decidim
    # account and how to unlink it (the link deep link may have leaked).
    #
    # It carries and renders no Telegram data: `extra` goes through the
    # arguments of the core event jobs (logged) and is stored with the
    # notification. The account page names the linked @username to the
    # signed-in user.
    #
    # The resource is the user (never destroyed), so the notification stays
    # renderable after the link is removed.
    class AccountLinkedEvent < Decidim::Events::SimpleEvent
      def resource_path
        url_helpers.telegram_account_path(locale: event_locale)
      end

      def resource_url
        url_helpers.telegram_account_url(host: user.organization.host, locale: event_locale)
      end

      private

      def url_helpers
        Decidim::Core::Engine.routes.url_helpers
      end

      def event_locale
        available = I18n.available_locales.map(&:to_s)
        available.include?(I18n.locale.to_s) ? I18n.locale : I18n.default_locale
      end
    end
  end
end
