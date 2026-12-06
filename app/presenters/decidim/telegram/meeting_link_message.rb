# frozen_string_literal: true

module Decidim
  module Telegram
    # Private-chat message (Bot API `parse_mode: "HTML"`) with a meeting's
    # date, place and link for one linked user, in that user's locale. Used
    # by the "Get the link" button (`/start ml_<id>`) and by the
    # `upcoming_meeting` reminder (`reminder: true`).
    #
    # What link goes in follows `MeetingLink#status`: the online URL only
    # when the meeting's iframe access level allows this user; otherwise an
    # explanation and the meeting page. Escaping and per-field limits are
    # the ones of `GroupNotificationMessage`.
    class MeetingLinkMessage < GroupNotificationMessage
      def self.locale_for(user, organization)
        available = I18n.available_locales.map(&:to_s)
        [user&.locale, organization.default_locale].find { |locale| available.include?(locale.to_s) } || I18n.default_locale
      end

      def initialize(meeting, bot, user:, locale: nil, reminder: false)
        super(meeting, bot)
        @user = user
        @locale = locale
        @reminder = reminder
      end

      def text
        with_locale { limit(lines.compact.join("\n")) }
      end

      def link
        @link ||= MeetingLink.new(resource, @user)
      end

      private

      def with_locale(&)
        I18n.with_locale(@locale.presence || self.class.locale_for(@user, organization), &)
      end

      def lines
        [
          "<b>#{lt(@reminder ? "reminder_header" : "header")}</b>",
          "<b>#{fit(translated_attribute(resource.title, organization), FIELD_LIMITS[:title])}</b>",
          message_t("meeting.when", start: format_time(resource.start_time), end: format_time(resource.end_time)),
          address_line
        ] + link_lines
      end

      def link_lines
        status = link.status
        lines = []
        lines << lt("online_url", url: fit(resource.online_meeting_url, FIELD_LIMITS[:online_url])) if status == :online_url
        lines << lt(status.to_s) unless status.in?([:online_url, :in_person])
        lines << lt("page_url", url: fit(resource_url, FIELD_LIMITS[:online_url]))
      end

      def lt(key, **)
        I18n.t("decidim.telegram.meeting_link.#{key}", **)
      end
    end
  end
end
