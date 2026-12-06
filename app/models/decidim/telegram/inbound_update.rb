# frozen_string_literal: true

module Decidim
  module Telegram
    # A raw update received from Telegram through the webhook. Stored before
    # any processing (unique per bot and `update_id`) and purged after
    # `Decidim::Telegram.inbound_updates_retention_days` days.
    class InboundUpdate < Decidim::Telegram::ApplicationRecord
      self.table_name = "decidim_telegram_inbound_updates"

      belongs_to :bot,
                 foreign_key: "decidim_telegram_bot_id",
                 class_name: "Decidim::Telegram::Bot",
                 inverse_of: :inbound_updates

      validates :update_id, presence: true

      scope :unprocessed, -> { where(processed_at: nil) }
      scope :created_before, ->(time) { where(created_at: ...time) }

      def processed?
        processed_at.present?
      end
    end
  end
end
