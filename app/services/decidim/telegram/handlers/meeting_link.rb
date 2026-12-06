# frozen_string_literal: true

module Decidim
  module Telegram
    module Handlers
      # `/start ml_<meeting_id>` in a PRIVATE chat, sent by the "Get the link"
      # button of the group notification. Answers the linked user with the
      # meeting's date, place and link following `MeetingLink` (D6).
      #
      # Only a linked, actionable account gets meeting data; an unknown
      # meeting, a meeting of another organization and a meeting the user
      # cannot see all get the same "not found". `Start` leaves this payload
      # to this handler, so identity link tokens keep working.
      class MeetingLink < Base
        COMMANDS = %w(start).freeze

        def self.handles?(context)
          super && Decidim::Telegram::MeetingLink.payload?(parse_command(context)[:args])
        end

        def call
          return reply_html("meeting_link.not_linked", account_url:) if account.nil?
          return reply_html("not_allowed", account_url:) unless account.actionable?

          user = account.user
          meeting = Decidim::Telegram::MeetingLink.find_meeting(organization, Decidim::Telegram::MeetingLink.meeting_id_from(args))
          return reply_html("meeting_link.not_found") unless Decidim::Telegram::MeetingLink.visible_to?(meeting, user)

          send_html(MeetingLinkMessage.new(meeting, bot, user:, locale: reply_locale).text)
        end

        private

        # Like `reply`, but sent as HTML with every interpolated value escaped.
        def reply_html(key, **values)
          escaped = values.transform_values { |value| ERB::Util.html_escape(value).to_str }
          send_html(I18n.with_locale(reply_locale) { I18n.t(key, scope: "decidim.telegram.bot", **escaped) })
        end

        def send_html(text)
          SendMessageJob.perform_later(bot.id, context.chat["id"], text, { "parse_mode" => "HTML" })
          text
        end
      end
    end
  end
end
