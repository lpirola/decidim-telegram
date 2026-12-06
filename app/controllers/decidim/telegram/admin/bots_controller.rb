# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Manages the Telegram bot of the current organization: create/edit,
      # test the connection (getMe), register the webhook and pause/resume.
      class BotsController < Decidim::Telegram::Admin::ApplicationController
        helper_method :bot

        def index
          enforce_permission_to :manage, :telegram_bot
        end

        def new
          enforce_permission_to :manage, :telegram_bot
          return redirect_to(bots_path) if bot

          @form = form(BotForm).instance
        end

        def create
          enforce_permission_to :manage, :telegram_bot
          @form = form(BotForm).from_params(params)

          CreateBot.call(@form) do
            on(:ok) do
              flash[:notice] = t("bots.create.success", scope: "decidim.telegram.admin")
              redirect_to bots_path
            end

            on(:invalid) do
              flash.now[:alert] = t("bots.create.error", scope: "decidim.telegram.admin")
              render :new, status: :unprocessable_content
            end
          end
        end

        def edit
          enforce_permission_to :manage, :telegram_bot
          @form = form(BotForm).from_model(scoped_bot, bot: scoped_bot)
        end

        def update
          enforce_permission_to :manage, :telegram_bot
          @form = form(BotForm).from_params(params, bot: scoped_bot)

          UpdateBot.call(@form, scoped_bot) do
            on(:ok) do
              flash[:notice] = t("bots.update.success", scope: "decidim.telegram.admin")
              redirect_to bots_path
            end

            on(:invalid) do
              flash.now[:alert] = t("bots.update.error", scope: "decidim.telegram.admin")
              render :edit, status: :unprocessable_content
            end
          end
        end

        def test_connection
          enforce_permission_to :manage, :telegram_bot

          TestBotConnection.call(scoped_bot) do
            on(:ok) { |username| flash[:notice] = t("bots.test_connection.success", scope: "decidim.telegram.admin", username:) }
            on(:invalid) { |reason| flash[:alert] = t("bots.test_connection.error", scope: "decidim.telegram.admin", reason:) }
          end

          redirect_to bots_path
        end

        def register_webhook
          enforce_permission_to :manage, :telegram_bot

          RegisterBotWebhook.call(scoped_bot, current_user) do
            on(:ok) { flash[:notice] = t("bots.register_webhook.success", scope: "decidim.telegram.admin") }
            on(:invalid) { |reason| flash[:alert] = t("bots.register_webhook.error", scope: "decidim.telegram.admin", reason:) }
          end

          redirect_to bots_path
        end

        def pause
          enforce_permission_to :manage, :telegram_bot

          PauseBot.call(scoped_bot, current_user) do
            on(:ok) { flash[:notice] = t("bots.pause.success", scope: "decidim.telegram.admin") }
            on(:invalid) { flash[:alert] = t("bots.pause.error", scope: "decidim.telegram.admin") }
          end

          redirect_to bots_path
        end

        def resume
          enforce_permission_to :manage, :telegram_bot

          ResumeBot.call(scoped_bot, current_user) do
            on(:ok) { flash[:notice] = t("bots.resume.success", scope: "decidim.telegram.admin") }
            on(:invalid) { flash[:alert] = t("bots.resume.error", scope: "decidim.telegram.admin") }
          end

          redirect_to bots_path
        end

        private

        def bot
          @bot ||= Decidim::Telegram::Bot.find_by(organization: current_organization)
        end

        # Raises RecordNotFound (404) for a bot of another organization.
        def scoped_bot
          @scoped_bot ||= Decidim::Telegram::Bot.where(organization: current_organization).find(params[:id])
        end
      end
    end
  end
end
