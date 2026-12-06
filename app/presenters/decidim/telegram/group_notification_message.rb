# frozen_string_literal: true

module Decidim
  module Telegram
    # Text (Bot API `parse_mode: "HTML"`) and inline keyboard of the group
    # notification about a new meeting or debate, in the organization's
    # default locale.
    #
    # Every value that comes from Decidim is HTML-escaped and cut to a
    # per-field limit, so the message stays under the 4096 characters the
    # Bot API accepts without ever splitting an entity or a tag.
    #
    # The online meeting URL is written only when the meeting is open to
    # everyone (`iframe_access_level_all?`) and the space is public (open
    # access mode); otherwise the group gets no URL at all and members ask
    # for it in private with the "Get the link" button.
    class GroupNotificationMessage
      include Decidim::TranslatableAttributes

      MAX_LENGTH = 4096
      ELLIPSIS = "…"
      # Per-field limits (escaped length). Their sum plus the labels stays
      # well under MAX_LENGTH.
      FIELD_LIMITS = { title: 600, space: 300, address: 900, online_url: 900 }.freeze
      MEETING_LINK_PREFIX = "ml_"

      attr_reader :resource, :bot

      def initialize(resource, bot)
        @resource = resource
        @bot = bot
      end

      def self.kind_for(resource)
        # By name: the host may not load decidim-meetings or decidim-debates.
        case resource.class.name
        when "Decidim::Meetings::Meeting" then :meetings
        when "Decidim::Debates::Debate" then :debates
        end
      end

      def kind
        self.class.kind_for(resource)
      end

      def meeting?
        kind == :meetings
      end

      def text
        with_locale do
          lines = meeting? ? meeting_lines : debate_lines
          limit(lines.compact.join("\n"))
        end
      end

      def reply_markup
        with_locale do
          keyboard = [[{ text: I18n.t("decidim.telegram.notifications.buttons.view"), url: resource_url }]]
          keyboard << [{ text: I18n.t("decidim.telegram.notifications.buttons.get_link"), url: bot.start_deep_link("#{MEETING_LINK_PREFIX}#{resource.id}") }] if meeting?
          { inline_keyboard: keyboard }
        end
      end

      private

      def organization
        @organization ||= resource.participatory_space.organization
      end

      def space
        resource.participatory_space
      end

      def with_locale(&)
        I18n.with_locale(organization.default_locale.presence || I18n.default_locale, &)
      end

      def header_lines(header_key)
        [
          "<b>#{message_t(header_key)}</b>",
          "<b>#{fit(translated_attribute(resource.title, organization), FIELD_LIMITS[:title])}</b>",
          message_t("space", space: fit(translated_attribute(space.title, organization), FIELD_LIMITS[:space]))
        ]
      end

      def meeting_lines
        header_lines("meeting.header") + [
          message_t("meeting.when", start: format_time(resource.start_time), end: format_time(resource.end_time)),
          message_t("meeting.type", type: message_t("meeting.types.#{resource.type_of_meeting}")),
          address_line,
          online_url_line
        ]
      end

      def debate_lines
        header_lines("debate.header")
      end

      def address_line
        return if resource.online?

        address = [translated_attribute(resource.location, organization), resource.address].map { |value| value.to_s.squish }.compact_blank.join(", ")
        return if address.blank?

        message_t("meeting.address", address: fit(address, FIELD_LIMITS[:address]))
      end

      def online_url_line
        return unless online_url_allowed?

        message_t("meeting.online_url", url: fit(resource.online_meeting_url, FIELD_LIMITS[:online_url]))
      end

      # D6: the online URL goes to a group only when everyone may see it and
      # the space is public.
      def online_url_allowed?
        return false if resource.in_person?
        return false if resource.online_meeting_url.blank?
        return false unless resource.iframe_access_level_all?

        public_space?
      end

      def public_space?
        return false unless space.published? && space.visible?
        return space.open? if space.respond_to?(:access_mode)

        true
      end

      def format_time(time)
        I18n.l(time.in_time_zone(organization.time_zone), format: :decidim_short)
      end

      def resource_url
        Decidim::ResourceLocatorPresenter.new(resource).url
      end

      # Not named `t`: i18n-tasks would read the relative keys as absolute.
      def message_t(key, **)
        I18n.t("decidim.telegram.notifications.#{key}", **)
      end

      # HTML-escapes `value` and, when longer than `max`, cuts the raw value
      # (before escaping, so no entity is split) and appends an ellipsis.
      def fit(value, max)
        raw = value.to_s.squish
        escaped = escape(raw)
        return escaped if escaped.length <= max

        loop do
          escaped = escape(raw) + ELLIPSIS
          return escaped if escaped.length <= max || raw.empty?

          raw = raw[0, raw.length - [escaped.length - max, 1].max]
        end
      end

      def escape(value)
        ERB::Util.html_escape(value).to_str
      end

      # Last guard: drop whole lines (each line is balanced HTML) until the
      # text fits.
      def limit(message)
        return message if message.length <= MAX_LENGTH

        lines = message.split("\n")
        lines.pop while lines.any? && (lines.join("\n").length + 1 + ELLIPSIS.length) > MAX_LENGTH
        "#{lines.join("\n")}\n#{ELLIPSIS}"
      end
    end
  end
end
