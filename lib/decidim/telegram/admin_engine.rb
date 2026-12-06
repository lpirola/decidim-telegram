# frozen_string_literal: true

require "decidim/telegram/admin"

module Decidim
  module Telegram
    # This is the engine that runs on the organization-level admin interface
    # of `Telegram`, mounted at /admin/telegram.
    class AdminEngine < ::Rails::Engine
      isolate_namespace Decidim::Telegram::Admin

      paths["db/migrate"] = nil
      paths["lib/tasks"] = nil

      routes do
        resources :bots, only: [:index, :new, :create, :edit, :update] do
          member do
            post :test_connection
            post :register_webhook
            post :pause
            post :resume
          end
        end

        # Telegram groups of a participatory space (space admins).
        scope "/spaces/:space_type/:space_slug", as: :space, constraints: { space_type: /participatory_processes|assemblies|conferences/ } do
          resources :chat_links, only: [:index, :update, :destroy] do
            post :generate_link, on: :collection
          end
        end

        root to: "bots#index"
      end

      def load_seed
        nil
      end
    end
  end
end
