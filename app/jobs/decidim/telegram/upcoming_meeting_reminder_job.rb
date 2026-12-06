# frozen_string_literal: true

module Decidim
  module Telegram
    # Sends the `upcoming_meeting` reminder in PRIVATE chat to the given
    # users that are registered in the meeting and have a linked, actionable
    # Telegram account at the organization's bot.
    #
    # Everything is checked again here, with the meeting reloaded: account
    # still linked and actionable, registration still there, meeting still
    # visible to the user (`MeetingLink.visible_to?`). The online URL follows
    # the same rule as the "Get the link" button (`MeetingLink#status`).
    # Each message is sent by `SendMessageJob` (429 retries, kill switch).
    class UpcomingMeetingReminderJob < Decidim::ApplicationJob
      queue_as :default
      # The arguments list the users registered in the meeting.
      self.log_arguments = false

      def perform(meeting_id, user_ids)
        meeting = MeetingLink.meeting_class&.find_by(id: meeting_id)
        return if meeting.nil? || meeting.organization.nil?

        bot = Bot.find_by(organization: meeting.organization)
        return if bot.nil? || !bot.active?

        bot.accounts.where(decidim_user_id: Array(user_ids)).includes(:user).find_each do |account|
          remind(meeting, bot, account)
        end
      end

      private

      def remind(meeting, bot, account)
        user = account.user
        return unless account.actionable?
        return unless meeting.has_registration_for?(user)
        return unless MeetingLink.visible_to?(meeting, user)

        text = MeetingLinkMessage.new(meeting, bot, user:, reminder: true).text
        SendMessageJob.perform_later(bot.id, account.telegram_user_id, text, { "parse_mode" => "HTML" })
      end
    end
  end
end
