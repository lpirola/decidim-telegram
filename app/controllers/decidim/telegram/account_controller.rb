# frozen_string_literal: true

module Decidim
  module Telegram
    # Telegram section of the user account: shows the linked Telegram
    # account, generates the single-use identity link deep link and unlinks.
    #
    # Only the signed-in user acts on their own link (`:user` permission with
    # `current_user:`), always scoped to the bot of the current organization.
    class AccountController < Decidim::ApplicationController
      include Decidim::UserProfile

      prepend_before_action :authenticate_user!

      helper_method :bot, :account, :deep_link, :link_token_ttl_minutes

      def show
        enforce_permission_to(:show, :user, current_user:)
      end

      def link
        enforce_permission_to(:update, :user, current_user:)

        error = link_error
        if error
          flash[:alert] = t(error, scope: "decidim.telegram.account.link")
          return redirect_to decidim.telegram_account_path
        end

        _token, raw_token = LinkToken.generate!(user: current_user, bot:)
        @deep_link = bot.start_deep_link(raw_token)
        # The page carries a single-use credential: do not cache it.
        response.headers["Cache-Control"] = "no-store"
        render :show
      end

      def destroy
        enforce_permission_to(:update, :user, current_user:)

        bot.accounts.where(user: current_user).destroy_all if bot
        flash[:notice] = t("decidim.telegram.account.destroy.success")
        redirect_to decidim.telegram_account_path
      end

      private

      attr_reader :deep_link

      def bot
        @bot ||= Bot.find_by(organization: current_organization)
      end

      def account
        return if bot.nil?

        @account ||= bot.accounts.find_by(user: current_user)
      end

      def link_token_ttl_minutes
        LinkToken::TTL.in_minutes.to_i
      end

      def link_error
        return "unavailable" unless bot&.active?
        return "not_allowed" unless Account.user_actionable?(current_user)

        "already_linked" if account
      end
    end
  end
end
