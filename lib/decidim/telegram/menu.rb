# frozen_string_literal: true

module Decidim
  module Telegram
    # Admin menu entry for the organization-level Telegram admin.
    class Menu
      ADMIN_ICON_NAME = "telegram-admin-line"

      def self.register_admin_menu_modules!
        Decidim.menu :admin_menu_modules do |menu|
          menu.add_item :telegram,
                        I18n.t("menu.telegram", scope: "decidim.telegram.admin"),
                        decidim_admin_telegram.bots_path,
                        icon_name: ADMIN_ICON_NAME,
                        position: 5,
                        active: :inclusive,
                        if: current_user&.admin?
        end
      end

      # Space admin menu => [manifest name, permission subject]. Menus of
      # modules that are not installed are never rendered.
      SPACE_ADMIN_MENUS = {
        admin_participatory_process_menu: ["participatory_processes", :process],
        admin_assembly_menu: ["assemblies", :assembly],
        conference_admin_menu: ["conferences", :conference]
      }.freeze

      # "Telegram groups" entry in the admin menu of each participatory
      # space, for the users that may manage the space (same check as the
      # controller) when the organization has a bot.
      def self.register_space_admin_menus!
        SPACE_ADMIN_MENUS.each do |menu_name, (space_type, subject)|
          Decidim.menu menu_name do |menu|
            menu.add_item :telegram_chat_links,
                          I18n.t("menu.chat_links", scope: "decidim.telegram.admin"),
                          decidim_admin_telegram.space_chat_links_path(space_type:, space_slug: current_participatory_space.slug),
                          icon_name: ADMIN_ICON_NAME,
                          position: 99,
                          if: Decidim::Telegram::Bot.exists?(organization: current_organization) &&
                              allowed_to?(:update, subject, subject => current_participatory_space)
          end
        end
      end

      # "Telegram" entry of the account pages, when the organization has a
      # bot.
      def self.register_user_menu!
        Decidim.menu :user_menu do |menu|
          menu.add_item :telegram,
                        I18n.t("menu.telegram", scope: "decidim.telegram.account"),
                        decidim.telegram_account_path,
                        position: 1.4,
                        if: Decidim::Telegram::Bot.exists?(organization: current_organization)
        end
      end
    end
  end
end
