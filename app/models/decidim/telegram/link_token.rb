# frozen_string_literal: true

require "digest"

module Decidim
  module Telegram
    # Single-use token of the identity link deep link
    # (`https://t.me/<bot>?start=<token>`).
    #
    # The token is random (`SecureRandom.urlsafe_base64(24)`, 32 chars, fits
    # the 64-char deep-link payload) and only its SHA256 digest is stored. It
    # expires after `TTL` and is consumed with a conditional UPDATE, so two
    # concurrent consumptions never both succeed.
    class LinkToken < Decidim::Telegram::ApplicationRecord
      self.table_name = "decidim_telegram_link_tokens"

      TTL = 15.minutes
      RAW_FORMAT = /\A[A-Za-z0-9_-]{32}\z/

      belongs_to :bot,
                 foreign_key: "decidim_telegram_bot_id",
                 class_name: "Decidim::Telegram::Bot",
                 inverse_of: :link_tokens
      belongs_to :user,
                 foreign_key: "decidim_user_id",
                 class_name: "Decidim::User"

      validates :token_digest, presence: true, uniqueness: true
      validates :expires_at, presence: true

      def self.digest(raw_token)
        Digest::SHA256.hexdigest(raw_token.to_s)
      end

      def self.well_formed?(raw_token)
        raw_token.is_a?(String) && RAW_FORMAT.match?(raw_token)
      end

      # Creates a token for `user` at `bot` and returns `[record, raw_token]`.
      # Earlier unconsumed tokens of the same user and bot are deleted, so
      # only the newest link works.
      def self.generate!(user:, bot:)
        raise ArgumentError, "user and bot belong to different organizations" if user.decidim_organization_id != bot.decidim_organization_id

        raw_token = SecureRandom.urlsafe_base64(24)
        record = transaction do
          where(bot:, user:, consumed_at: nil).delete_all
          create!(bot:, user:, token_digest: digest(raw_token), expires_at: TTL.from_now)
        end
        [record, raw_token]
      end

      # The token record of `raw_token`, or nil (malformed or unknown).
      def self.lookup(raw_token)
        return unless well_formed?(raw_token)

        find_by(token_digest: digest(raw_token))
      end

      def consumed?
        consumed_at.present?
      end

      def expired?(now = Time.current)
        expires_at <= now
      end

      # Atomically marks the token as consumed. Returns true only for the one
      # caller whose UPDATE hit a row still unconsumed and not expired.
      def consume!
        now = Time.current
        updated = self.class
                      .where(id:, consumed_at: nil)
                      .where(self.class.arel_table[:expires_at].gt(now))
                      .update_all(consumed_at: now, updated_at: now) # rubocop:disable Rails/SkipsModelValidations -- the atomic conditional UPDATE is the point
        return false unless updated == 1

        self.consumed_at = now
        true
      end
    end
  end
end
