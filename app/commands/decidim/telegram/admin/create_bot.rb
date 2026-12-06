# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Creates the bot of the current organization in `draft` status.
      class CreateBot < Decidim::Command
        def initialize(form)
          @form = form
        end

        def call
          return broadcast(:invalid) if form.invalid?

          bot = Decidim.traceability.perform_action!(:create, Decidim::Telegram::Bot, form.current_user) do
            Decidim::Telegram::Bot.create!(
              organization: form.current_organization,
              username: form.username,
              token: form.token,
              status: "draft"
            )
          end

          broadcast(:ok, bot)
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
          form.errors.add(:username, :taken)
          broadcast(:invalid)
        end

        private

        attr_reader :form
      end
    end
  end
end
