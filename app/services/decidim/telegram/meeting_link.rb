# frozen_string_literal: true

module Decidim
  module Telegram
    # Rules of the meeting link sent in PRIVATE chat (D6): the "Get the link"
    # button of the group notification (`/start ml_<meeting_id>`) and the
    # `upcoming_meeting` reminder.
    #
    # - `find_meeting` only finds meetings of the bot's organization.
    # - `visible_to?` checks again, for the linked user, what the web would
    #   show: meeting published, not hidden nor trashed; component and space
    #   published and not trashed; a private (restricted) space only for its
    #   members; a private meeting only when the core `visible_for` rule lets
    #   the user see it.
    # - `status` decides what the user gets: the online URL only when
    #   `meeting.iframe_access_level_allowed_for_user?(user)`; otherwise an
    #   explanation and the meeting page; in-person meetings get the address.
    class MeetingLink
      PAYLOAD_FORMAT = /\A#{GroupNotificationMessage::MEETING_LINK_PREFIX}(\d{1,18})\z/

      class << self
        def payload?(payload)
          PAYLOAD_FORMAT.match?(payload.to_s)
        end

        def meeting_id_from(payload)
          match = PAYLOAD_FORMAT.match(payload.to_s)
          match && match[1].to_i
        end

        # By name: the host may not load decidim-meetings.
        def meeting_class
          "Decidim::Meetings::Meeting".safe_constantize
        end

        # The meeting `id` of `organization`, or nil (unknown id and meeting
        # of another organization alike).
        def find_meeting(organization, id)
          return if meeting_class.nil? || organization.nil? || id.blank?

          meeting = meeting_class.find_by(id:)
          meeting if meeting&.organization&.id == organization.id
        end

        def visible_to?(meeting, user)
          return false if meeting.nil? || user.nil?
          return false unless meeting.published?
          return false if meeting.hidden? || meeting.deleted_at.present?
          return false unless visible_space?(meeting.component, user)
          return false if meeting.private_meeting? && !meeting.current_user_can_visit_meeting?(user)

          true
        end

        private

        def visible_space?(component, user)
          return false unless component&.published? && component.deleted_at.blank?

          space = component.participatory_space
          return false unless space&.published? && space.try(:deleted_at).blank?
          return true if space.visible?

          # Restricted space: members (and space roles) only.
          space.can_participate?(user)
        end
      end

      attr_reader :meeting, :user

      def initialize(meeting, user)
        @meeting = meeting
        @user = user
      end

      # :withdrawn, :closed (closed or already over), :in_person,
      # :online_url_pending (online/hybrid without URL), :online_url
      # (allowed) or :online_not_allowed.
      def status
        return :withdrawn if meeting.withdrawn?
        return :closed if meeting.closed? || meeting.past?
        return :in_person if meeting.in_person?
        return :online_url_pending if meeting.online_meeting_url.blank?

        meeting.iframe_access_level_allowed_for_user?(user) ? :online_url : :online_not_allowed
      end

      def online_url_allowed?
        status == :online_url
      end
    end
  end
end
