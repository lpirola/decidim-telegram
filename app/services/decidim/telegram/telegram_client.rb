# frozen_string_literal: true

require "net/http"
require "json"

module Decidim
  module Telegram
    # Minimal client for the Telegram Bot API (https://core.telegram.org/bots/api)
    # over Net::HTTP. Every method returns the `result` of the API response or
    # raises a `TelegramClient::Error`.
    #
    # The bot token is part of the request path, so it is never included in
    # error messages.
    class TelegramClient
      DEFAULT_BASE_URL = "https://api.telegram.org"

      # Base error. `error_code`, `description` and `parameters`
      # (`ResponseParameters`, e.g. `migrate_to_chat_id`) come from the API body.
      class Error < StandardError
        attr_reader :error_code, :description, :parameters

        def initialize(message = nil, error_code: nil, description: nil, parameters: nil)
          @error_code = error_code
          @description = description
          @parameters = parameters.is_a?(Hash) ? parameters : {}
          super(message || description || "Telegram API error")
        end

        # New chat id of a group that became a supergroup (400 on send).
        def migrate_to_chat_id
          parameters["migrate_to_chat_id"]
        end
      end

      # The API answered `ok: false` (e.g. 400, 401, 403).
      class ApiError < Error; end

      # HTTP 429: wait `retry_after` seconds before retrying.
      class RateLimitedError < Error
        attr_reader :retry_after

        def initialize(message = nil, retry_after:, **)
          @retry_after = retry_after
          super(message, **)
        end
      end

      # Timeout, connection failure or an unparseable answer.
      class NetworkError < Error; end

      NETWORK_ERRORS = [
        Net::OpenTimeout, Net::ReadTimeout, SocketError, EOFError, IOError,
        Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH, OpenSSL::SSL::SSLError
      ].freeze

      def initialize(token, base_url: DEFAULT_BASE_URL, open_timeout: 5, read_timeout: 10)
        raise ArgumentError, "Telegram bot token is missing" if token.blank?

        @token = token
        @base_url = base_url
        @open_timeout = open_timeout
        @read_timeout = read_timeout
      end

      def get_me # rubocop:disable Naming/AccessorMethodName
        request("getMe")
      end

      def set_webhook(url:, secret_token:, allowed_updates: nil, drop_pending_updates: false)
        request("setWebhook", {
          url:,
          secret_token:,
          allowed_updates:,
          drop_pending_updates:
        }.compact)
      end

      def delete_webhook(drop_pending_updates: false)
        request("deleteWebhook", drop_pending_updates:)
      end

      def send_message(chat_id:, text:, **options)
        request("sendMessage", { chat_id:, text: }.merge(options).compact)
      end

      def answer_callback_query(callback_query_id:, **options)
        request("answerCallbackQuery", { callback_query_id: }.merge(options).compact)
      end

      private

      attr_reader :token, :base_url, :open_timeout, :read_timeout

      def request(method_name, params = {})
        uri = URI.parse("#{base_url}/bot#{token}/#{method_name}")
        response = post(uri, params)
        handle_response(method_name, response)
      rescue *NETWORK_ERRORS => e
        raise NetworkError, "Telegram #{method_name} failed: #{e.class}"
      end

      def post(uri, params)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = open_timeout
        http.read_timeout = read_timeout

        post_request = Net::HTTP::Post.new(uri.request_uri)
        post_request["Content-Type"] = "application/json"
        post_request.body = params.to_json
        http.request(post_request)
      end

      def handle_response(method_name, response)
        body = parse_body(method_name, response)
        return body["result"] if body["ok"] == true && response.is_a?(Net::HTTPSuccess)

        error_code = body["error_code"] || response.code.to_i
        description = body["description"].to_s.presence || "HTTP #{response.code}"
        message = "Telegram #{method_name} failed (#{error_code}): #{description}"
        parameters = body["parameters"]

        if error_code.to_i == 429
          retry_after = body.dig("parameters", "retry_after").to_i
          raise RateLimitedError.new(message, error_code:, description:, parameters:, retry_after:)
        end

        raise ApiError.new(message, error_code:, description:, parameters:)
      end

      def parse_body(method_name, response)
        parsed = JSON.parse(response.body.to_s)
        raise NetworkError, "Telegram #{method_name}: unexpected response (HTTP #{response.code})" unless parsed.is_a?(Hash)

        parsed
      rescue JSON::ParserError
        raise NetworkError, "Telegram #{method_name}: invalid JSON response (HTTP #{response.code})"
      end
    end
  end
end
