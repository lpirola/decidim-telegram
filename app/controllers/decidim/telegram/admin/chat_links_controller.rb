# frozen_string_literal: true

module Decidim
  module Telegram
    module Admin
      # Telegram groups of a participatory space (process, assembly or
      # conference): lists the linked groups, generates the
      # `?startgroup=<token>` link, switches the meeting/debate notifications
      # and unlinks.
      #
      # Access is decided by the space's OWN permissions class
      # (`:update, :process|:assembly|:conference`), so organization admins
      # and the admins of THIS space are allowed, and other space roles,
      # admins of other spaces and participants are not. Users of another
      # organization are always denied.
      class ChatLinksController < Decidim::Admin::ApplicationController
        include Decidim::Admin::ParticipatorySpaceAdminContext

        # Space manifest name => permission subject (and context key) of the
        # space's permissions class.
        SPACE_SUBJECTS = {
          "participatory_processes" => :process,
          "assemblies" => :assembly,
          "conferences" => :conference
        }.freeze

        participatory_space_admin_layout

        helper_method :bot, :chat_links, :startgroup_link, :space_route_params, :link_token_ttl_minutes

        # Each action checks the permission itself (`.ai/security.md` §1: no
        # controller-level filter that could be skipped).
        def index
          enforce_permission_to(:update, space_subject, **space_permission_context)
        end

        def generate_link
          enforce_permission_to(:update, space_subject, **space_permission_context)

          unless bot&.active?
            flash[:alert] = t("decidim.telegram.admin.chat_links.generate_link.unavailable")
            return redirect_to(chat_links_path)
          end

          _token, raw_token = GroupLinkToken.generate!(user: current_user, bot:, participatory_space: current_participatory_space)
          @startgroup_link = bot.startgroup_deep_link(raw_token)
          # The page carries a single-use credential: do not cache it.
          response.headers["Cache-Control"] = "no-store"
          render :index
        end

        def update
          enforce_permission_to(:update, space_subject, **space_permission_context)

          chat_link.update!(notification_params)
          flash[:notice] = t("decidim.telegram.admin.chat_links.update.success")
          redirect_to chat_links_path
        end

        def destroy
          enforce_permission_to(:update, space_subject, **space_permission_context)

          chat_link.destroy!
          flash[:notice] = t("decidim.telegram.admin.chat_links.destroy.success")
          redirect_to chat_links_path
        end

        private

        attr_reader :startgroup_link

        # Permission context of the space's permissions class. Users of
        # another organization are refused before it is even asked.
        def space_permission_context
          raise Decidim::ActionForbidden unless current_user && current_user.decidim_organization_id == current_organization.id

          { space_subject => current_participatory_space }
        end

        def space_manifest
          @space_manifest ||= Decidim.find_participatory_space_manifest(params[:space_type]) if SPACE_SUBJECTS.has_key?(params[:space_type].to_s)
          @space_manifest || raise(ActiveRecord::RecordNotFound)
        end

        def space_subject
          SPACE_SUBJECTS.fetch(space_manifest.name.to_s)
        end

        def current_participatory_space
          @current_participatory_space ||= begin
            model = space_manifest.model_class_name.constantize
            spaces = model.where(organization: current_organization)
            spaces = spaces.where(deleted_at: nil) if model.column_names.include?("deleted_at")
            spaces.find_by!(slug: params[:space_slug].to_s)
          end
        end

        def permission_class_chain
          [space_manifest.permissions_class, ::Decidim::Admin::Permissions]
        end

        def permissions_context
          super.merge(current_participatory_space:)
        end

        def bot
          @bot ||= Decidim::Telegram::Bot.find_by(organization: current_organization)
        end

        def chat_links
          return ChatLink.none unless bot

          bot.chat_links.for_space(current_participatory_space).order(:created_at)
        end

        # Raises RecordNotFound (404) for a link of another space or bot.
        def chat_link
          @chat_link ||= chat_links.find(params[:id])
        end

        def notification_params
          permitted = params.expect(chat_link: [:notify_meetings, :notify_debates])
          permitted.to_h.transform_values { |value| ActiveModel::Type::Boolean.new.cast(value) || false }
        end

        def space_route_params
          { space_type: space_manifest.name.to_s, space_slug: current_participatory_space.slug }
        end

        def chat_links_path
          space_chat_links_path(**space_route_params)
        end

        def link_token_ttl_minutes
          GroupLinkToken::TTL.in_minutes.to_i
        end
      end
    end
  end
end
