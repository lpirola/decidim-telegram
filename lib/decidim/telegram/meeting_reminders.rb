# frozen_string_literal: true

module Decidim
  module Telegram
    # Subscribes to `decidim.events.meetings.upcoming_meeting` (published by
    # the core `UpcomingMeetingNotificationJob` to the meeting's followers)
    # and enqueues `UpcomingMeetingReminderJob` for the notified users that
    # are registered in the meeting and linked to the organization's bot.
    # Nothing goes to groups.
    module MeetingReminders
      EVENT = "decidim.events.meetings.upcoming_meeting"

      def self.subscribe!
        Decidim::EventsManager.subscribe(EVENT) do |_event_name, data|
          enqueue(data)
        end
      end

      # Must never raise: it runs inside the core job that notifies the
      # meeting's followers.
      def self.enqueue(data)
        meeting = data[:resource]
        organization = meeting.try(:organization)
        return if organization.nil?

        bot = Decidim::Telegram::Bot.find_by(organization:)
        return if bot.nil? || !bot.active?

        user_ids = (Array(data[:affected_users]) + Array(data[:followers])).filter_map { |user| user.try(:id) }.uniq
        return if user_ids.empty?

        recipient_ids = bot.accounts
                           .where(decidim_user_id: user_ids)
                           .where(decidim_user_id: meeting.registrations.select(:decidim_user_id))
                           .pluck(:decidim_user_id)
        return if recipient_ids.empty?

        Decidim::Telegram::UpcomingMeetingReminderJob.perform_later(meeting.id, recipient_ids)
      rescue StandardError => e
        Rails.logger.error("[decidim-telegram] could not enqueue the meeting reminder: #{e.class}: #{e.message}")
        nil
      end
    end
  end
end
