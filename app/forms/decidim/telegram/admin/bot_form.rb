# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Form to create or edit the organization's bot.
      #
      # `token` is write-only: it is never prefilled, and a blank value on
      # edit keeps the stored token (the decision lives in `UpdateBot`).
      class BotForm < Decidim::Form
        mimic :bot

        attribute :username, String
        attribute :token, String

        validates :username, presence: true, format: { with: Decidim::Telegram::Bot::USERNAME_FORMAT }
        validates :token, presence: true, unless: :persisted_bot?
        validates :token, format: { with: Decidim::Telegram::Bot::TOKEN_FORMAT }, allow_blank: true
        validate :one_bot_per_organization, unless: :persisted_bot?

        def self.from_model(model)
          super.tap { |form| form.token = nil }
        end

        def username=(value)
          super(value.to_s.strip.delete_prefix("@"))
        end

        def token=(value)
          super(value.to_s.strip.presence)
        end

        private

        def persisted_bot?
          context&.bot.present?
        end

        def one_bot_per_organization
          return unless Decidim::Telegram::Bot.exists?(organization: current_organization)

          errors.add(:username, :taken)
        end
      end
    end
  end
end
