# frozen_string_literal: true

module Decidim
  module Telegram
    # Subscribes to the Decidim events of new meetings and debates and
    # enqueues `NotifyGroupsJob` when the resource's space has a Telegram
    # group that wants them. The job checks visibility again before sending.
    module GroupNotifications
      EVENTS = {
        "decidim.events.meetings.meeting_created" => :meetings,
        "decidim.events.debates.debate_created" => :debates
      }.freeze

      def self.subscribe!
        EVENTS.each do |event, kind|
          Decidim::EventsManager.subscribe(event) do |_event_name, data|
            enqueue(data, kind)
          end
        end
      end

      # Runs inside the core command (often in its transaction): it must never
      # raise, or it would roll back the meeting or debate.
      def self.enqueue(data, kind)
        # The participant `CreateDebate` publishes `debate_created` twice: for
        # the author's followers (`type: "user"`) and for the space's.
        return if kind == :debates && data.dig(:extra, :type).to_s == "user"

        resource = data[:resource]
        space = resource.try(:participatory_space)
        return if space.nil?
        return unless Decidim::Telegram::ChatLink.active_for_space(space, kind:).exists?

        Decidim::Telegram::NotifyGroupsJob.perform_later(resource.to_global_id.to_s)
      rescue StandardError => e
        Rails.logger.error("[decidim-telegram] could not enqueue the group notification: #{e.class}: #{e.message}")
        nil
      end
    end
  end
end
