# frozen_string_literal: true

require "rails"
require "decidim/core"
require "decidim/telegram/menu"
require "decidim/telegram/group_notifications"
require "decidim/telegram/meeting_reminders"
require "decidim/telegram/account_cleanup"

module Decidim
  module Telegram
    # This is the engine that runs on the public interface of Telegram.
    #
    # The public surface (the bot webhook) must have a stable URL without a
    # locale prefix, because it is registered at Telegram via `setWebhook`.
    # So its routes are appended directly to the Decidim core routes instead
    # of mounting this engine.
    class Engine < ::Rails::Engine
      isolate_namespace Decidim::Telegram

      initializer "decidim_telegram.mount_admin_routes" do
        Decidim::Core::Engine.routes do
          extend Decidim::Routes::LocaleRedirects

          scope "/:locale", **locale_scope_options do
            mount Decidim::Telegram::AdminEngine, at: "/admin/telegram", as: "decidim_admin_telegram"
          end
        end
      end

      initializer "decidim_telegram.public_routes" do
        Decidim::Core::Engine.routes do
          # `module: "telegram"` (not "decidim/telegram"): routes appended to
          # Decidim::Core::Engine are already namespaced under `decidim`.
          scope module: "telegram" do
            post "/telegram/webhooks/:bot_id", to: "webhooks#receive", as: :telegram_webhook, constraints: { bot_id: /\d+/ }
          end
        end
      end

      # Telegram section of the user account (identity link). Signed-in
      # users only; the controller also authenticates.
      initializer "decidim_telegram.account_routes" do
        Decidim::Core::Engine.routes do
          extend Decidim::Routes::LocaleRedirects

          authenticate(:user) do
            scope "/:locale", **locale_scope_options do
              scope module: "telegram" do
                get "/telegram/account", to: "account#show", as: :telegram_account
                post "/telegram/account/link", to: "account#link", as: :telegram_account_link
                delete "/telegram/account", to: "account#destroy"
              end
            end
          end
        end
      end

      # Private-chat commands of the identity link. Group handlers (later
      # tasks) must not take a private `/start`.
      config.to_prepare do
        Decidim::Telegram::UpdateRouter.register(:start, Decidim::Telegram::Handlers::Start)
        Decidim::Telegram::UpdateRouter.register(:profile, Decidim::Telegram::Handlers::Profile)
        Decidim::Telegram::UpdateRouter.register(:unlink, Decidim::Telegram::Handlers::Unlink)
        # Group link: `/start <token>` in a group, bot removed, group
        # upgraded to supergroup.
        Decidim::Telegram::UpdateRouter.register(:group_start, Decidim::Telegram::Handlers::GroupStart)
        Decidim::Telegram::UpdateRouter.register(:bot_removed, Decidim::Telegram::Handlers::BotRemoved)
        Decidim::Telegram::UpdateRouter.register(:chat_migration, Decidim::Telegram::Handlers::ChatMigration)
        # "Get the link" button: `/start ml_<meeting_id>` in a private chat
        # (`Start` leaves that payload to it).
        Decidim::Telegram::UpdateRouter.register(:meeting_link, Decidim::Telegram::Handlers::MeetingLink)
      end

      # Group notifications of new meetings and debates. After initialize,
      # like Decidim's own `subscribe_events!`, so it subscribes once.
      initializer "decidim_telegram.group_notifications" do
        config.after_initialize do
          Decidim::Telegram::GroupNotifications.subscribe!
        end
      end

      # Private reminder of upcoming meetings to registered, linked users.
      initializer "decidim_telegram.meeting_reminders" do
        config.after_initialize do
          Decidim::Telegram::MeetingReminders.subscribe!
        end
      end

      # LGPD: a deleted Decidim account loses its Telegram link and tokens.
      initializer "decidim_telegram.account_cleanup" do
        config.after_initialize do
          Decidim::Telegram::AccountCleanup.subscribe!
        end
      end

      # The bot credentials (admin bot form). The body of a Telegram update is
      # not filtered here, app-wide: `WebhooksController` logs none of its
      # keys, whatever the update type.
      initializer "decidim_telegram.param_filtering" do |app|
        app.config.filter_parameters += [:token, :webhook_secret, :secret_token]
      end

      initializer "decidim_telegram.register_icons", after: "decidim_core.register_icons" do
        Decidim.icons.register(
          name: Decidim::Telegram::Menu::ADMIN_ICON_NAME,
          icon: "telegram-line",
          category: "system",
          description: "Telegram administration",
          engine: :telegram
        )
      end

      initializer "decidim_telegram.menu", after: "decidim_telegram.register_icons" do
        Decidim::Telegram::Menu.register_admin_menu_modules!
        Decidim::Telegram::Menu.register_user_menu!
        Decidim::Telegram::Menu.register_space_admin_menus!
      end
    end
  end
end
