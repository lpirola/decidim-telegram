# frozen_string_literal: true

module Decidim
  module Telegram
    # The Telegram bot of an organization (one bot per organization).
    #
    # The bot token and the webhook secret are stored encrypted with
    # `Decidim::AttributeEncryptor` (through `Decidim::RecordEncryptor`) and
    # are never rendered nor written to the action log.
    class Bot < Decidim::Telegram::ApplicationRecord
      include Decidim::RecordEncryptor

      self.table_name = "decidim_telegram_bots"

      STATUSES = %w(draft active paused).freeze
      USERNAME_FORMAT = /\A[A-Za-z][A-Za-z0-9_]{4,31}\z/
      TOKEN_FORMAT = /\A\d+:[A-Za-z0-9_-]+\z/

      encrypt_attribute :token, type: :string
      encrypt_attribute :webhook_secret, type: :string

      belongs_to :organization,
                 foreign_key: "decidim_organization_id",
                 class_name: "Decidim::Organization"

      has_many :inbound_updates,
               class_name: "Decidim::Telegram::InboundUpdate",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      has_many :accounts,
               class_name: "Decidim::Telegram::Account",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      has_many :link_tokens,
               class_name: "Decidim::Telegram::LinkToken",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      has_many :outbound_messages,
               class_name: "Decidim::Telegram::OutboundMessage",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      has_many :chat_links,
               class_name: "Decidim::Telegram::ChatLink",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      has_many :group_link_tokens,
               class_name: "Decidim::Telegram::GroupLinkToken",
               foreign_key: "decidim_telegram_bot_id",
               inverse_of: :bot,
               dependent: :delete_all

      validates :username, presence: true, format: { with: USERNAME_FORMAT }
      validates :status, inclusion: { in: STATUSES }
      validates :organization, uniqueness: true

      STATUSES.each do |status_name|
        define_method(:"#{status_name}?") { status == status_name }
      end

      # Secret sent to Telegram in `setWebhook(secret_token:)` and echoed back
      # in the `X-Telegram-Bot-Api-Secret-Token` header. Telegram accepts
      # 1-256 chars of `A-Za-z0-9_-`.
      def self.generate_webhook_secret
        SecureRandom.alphanumeric(64)
      end

      def self.log_presenter_class_for(_log)
        Decidim::Telegram::AdminLog::BotPresenter
      end

      # Constant-time comparison of the header sent by Telegram against THIS
      # bot's secret. A bot without a secret never authenticates.
      def valid_webhook_secret?(candidate)
        secret = webhook_secret
        return false if secret.blank? || candidate.blank?

        ActiveSupport::SecurityUtils.secure_compare(secret, candidate.to_s)
      end

      def client
        Decidim::Telegram::TelegramClient.new(token)
      end

      # Deep link that opens a private chat with the bot and sends
      # `/start <payload>` (payload: up to 64 chars of `A-Za-z0-9_-`).
      def start_deep_link(payload)
        "https://t.me/#{username}?start=#{payload}"
      end

      # Deep link that asks the user to pick a group, adds the bot to it and
      # sends `/start <payload>` in the group.
      def startgroup_deep_link(payload)
        "https://t.me/#{username}?startgroup=#{payload}"
      end
    end
  end
end
