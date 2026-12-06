# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Permissions of the organization-level Telegram admin: only the
      # administrators of the current organization manage its bot.
      class Permissions < Decidim::DefaultPermissions
        def permissions
          return permission_action unless permission_action.scope == :admin
          return permission_action unless permission_action.subject == :telegram_bot
          return permission_action unless user

          toggle_allow(user.admin? && user.decidim_organization_id == organization&.id)

          permission_action
        end

        private

        def organization
          context[:current_organization]
        end
      end
    end
  end
end
