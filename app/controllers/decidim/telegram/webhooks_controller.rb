# frozen_string_literal: true

module Decidim
  module Telegram
    # Public endpoint that receives the updates of a bot
    # (`POST /telegram/webhooks/:bot_id`, registered at Telegram with
    # `setWebhook`).
    #
    # Inherits from `ActionController::API`: no session, no cookies, so there
    # is no CSRF surface and nothing to skip. Telegram authenticates itself
    # with the `X-Telegram-Bot-Api-Secret-Token` header, compared in constant
    # time against the secret of the bot in the URL.
    #
    # Contract: authenticate, persist the raw update (unique per bot and
    # `update_id`), enqueue processing and answer 200 fast. A redelivered
    # update is answered 200 without a new row nor a new job.
    class WebhooksController < ActionController::API
      SECRET_HEADER = "X-Telegram-Bot-Api-Secret-Token"

      # Log filter of this endpoint only: every parameter but these is
      # `[FILTERED]` in `Parameters:`. An allow-list, so any update type
      # (and any key Telegram adds later) stays out of the log: updates
      # carry names, usernames, ids and free text, and a link token arrives
      # as the VALUE of `message.text`.
      LOGGED_PARAMETERS = %w(controller action bot_id update_id).freeze
      LOG_FILTER = /\A(?!(?:#{LOGGED_PARAMETERS.join("|")})\z)/

      # Authenticated by the bot secret header (Telegram has no Decidim user),
      # so there is no permission check to run.
      def receive # rubocop:disable Decidim/EnforcePermissionTo
        # Path parameters only: the body is parsed after authentication.
        bot = Decidim::Telegram::Bot.where(organization: current_organization).find_by(id: request.path_parameters[:bot_id])
        return head :unauthorized unless authentic?(bot)
        # Paused (or never activated) bot: accept so Telegram stops
        # redelivering, but store nothing.
        return head :ok unless bot.active?

        update = parsed_update
        return head :bad_request if update.nil?

        inbound_update_id = store(bot, update)
        Decidim::Telegram::ProcessInboundUpdateJob.perform_later(inbound_update_id) if inbound_update_id

        head :ok
      end

      private

      # Runs before `ActionController::Instrumentation#process_action`, which
      # logs `request.filtered_parameters`. Only the log is affected: the
      # update is read from `request.raw_post`.
      def process_action(*)
        request.set_header("action_dispatch.parameter_filter", [LOG_FILTER])
        super
      end

      # The bot must belong to the organization of the requested host (the
      # webhook URL is built with the organization host) and the header must
      # match THAT bot's secret.
      def authentic?(bot)
        return false if bot.nil? || current_organization.nil?

        bot.valid_webhook_secret?(request.headers[SECRET_HEADER])
      end

      def current_organization
        request.env["decidim.current_organization"]
      end

      def parsed_update
        update = JSON.parse(request.raw_post.to_s)
        return unless update.is_a?(Hash) && update["update_id"].is_a?(Integer)

        update
      rescue JSON::ParserError
        nil
      end

      # INSERT ... ON CONFLICT DO NOTHING on the unique (bot, update_id)
      # index: atomic under concurrent redeliveries and it does not abort
      # the surrounding transaction. Returns the new row id, or nil for a
      # duplicate.
      def store(bot, update)
        result = Decidim::Telegram::InboundUpdate.insert_all( # rubocop:disable Rails/SkipsModelValidations
          [{ decidim_telegram_bot_id: bot.id, update_id: update["update_id"], payload: update }],
          unique_by: :index_decidim_telegram_inbound_updates_on_bot_and_update,
          returning: [:id]
        )
        result.rows.first&.first
      end
    end
  end
end
