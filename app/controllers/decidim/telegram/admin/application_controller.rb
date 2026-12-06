# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Base controller of the organization-level Telegram admin engine.
      class ApplicationController < Decidim::Admin::ApplicationController
        register_permissions(
          ::Decidim::Telegram::Admin::ApplicationController,
          ::Decidim::Telegram::Admin::Permissions
        )

        protected

        def permission_class_chain
          ::Decidim.permissions_registry.chain_for(::Decidim::Telegram::Admin::ApplicationController)
        end

        def permission_scope
          :admin
        end
      end
    end
  end
end
