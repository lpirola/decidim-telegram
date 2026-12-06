# frozen_string_literal: true

module Decidim
  module Telegram
    # Sends a text message with the bot (`sendMessage`).
    #
    # Rate limits (HTTP 429): the job is re-enqueued after exactly the
    # `retry_after` seconds Telegram asks for (no jitter, no backoff), up to
    # `MAX_ATTEMPTS` executions; then the message is dropped and logged.
    # The message is sent only while the bot is active (kill switch).
    class SendMessageJob < Decidim::ApplicationJob
      queue_as :default
      # The arguments carry the chat id (the Telegram user id) and the text
      # (nicknames, profile and online meeting URLs): keep them out of logs.
      self.log_arguments = false

      MAX_ATTEMPTS = 5

      rescue_from TelegramClient::RateLimitedError do |error|
        if executions < MAX_ATTEMPTS
          retry_job(wait: [error.retry_after.to_i, 1].max.seconds)
        else
          Rails.logger.warn("[decidim-telegram] sendMessage dropped after #{executions} rate-limited attempts (bot #{arguments.first})")
        end
      end

      # 400/403 (e.g. the user blocked the bot): retrying does not help.
      rescue_from TelegramClient::ApiError do |error|
        Rails.logger.warn("[decidim-telegram] sendMessage failed (bot #{arguments.first}): #{error.error_code}")
      end

      retry_on TelegramClient::NetworkError, wait: :polynomially_longer, attempts: MAX_ATTEMPTS

      def perform(bot_id, chat_id, text, options = {})
        bot = Decidim::Telegram::Bot.find_by(id: bot_id)
        return if bot.nil? || !bot.active?

        bot.client.send_message(chat_id:, text:, **options.symbolize_keys)
      end
    end
  end
end
