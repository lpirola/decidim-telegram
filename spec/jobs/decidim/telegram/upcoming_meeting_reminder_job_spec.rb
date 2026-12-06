# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::UpcomingMeetingReminderJob do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, :with_steps, organization:) }
  let(:component) { create(:meeting_component, participatory_space: space) }
  let(:online_url) { "https://meet.example.org/room" }
  let(:meeting) do
    create(:meeting, :published, :online, :registered_iframe_access_level, component:, title: { en: "Budget assembly" }, online_meeting_url: online_url, start_time: 1.day.from_now)
  end
  let(:url) { "https://api.telegram.org/bot#{bot.token}/sendMessage" }
  let!(:group) { create(:telegram_chat_link, bot:, participatory_space: space) }

  # Registered and linked: the only one who gets the reminder.
  let!(:registered_linked) { linked_user(registered: true) }
  let!(:registered_unlinked) { create(:user, :confirmed, organization:).tap { |user| register_and_follow(user) } }
  let!(:linked_not_registered) { linked_user(registered: false) }
  let!(:registered_linked_blocked) { linked_user(registered: true).tap { |account| account.user.update!(blocked: true, blocked_at: Time.current) } }

  before do
    stub_request(:post, url).to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def register_and_follow(user)
    create(:registration, meeting:, user:)
    create(:follow, followable: meeting, user:)
  end

  def linked_user(registered:)
    account = create(:telegram_account, bot:, user: create(:user, :confirmed, organization:))
    registered ? register_and_follow(account.user) : create(:follow, followable: meeting, user: account.user)
    account
  end

  # Runs the core job that publishes `decidim.events.meetings.upcoming_meeting`.
  def remind
    checksum = Decidim::Meetings::UpcomingMeetingNotificationJob.generate_checksum(meeting)
    perform_enqueued_jobs(only: [described_class, Decidim::Telegram::SendMessageJob]) do
      Decidim::Meetings::UpcomingMeetingNotificationJob.perform_now(meeting.id, checksum)
    end
  end

  def sent_bodies
    WebMock::RequestRegistry.instance.requested_signatures.hash.flat_map do |signature, count|
      signature.uri.to_s.end_with?("/sendMessage") ? [JSON.parse(signature.body)] * count : []
    end
  end

  it "sends the reminder only to registered, linked users, in private" do
    remind

    when_text = "When: #{I18n.l(meeting.start_time.in_time_zone(organization.time_zone), format: :decidim_short)}"
    expect(sent_bodies.size).to eq(1)
    expect(sent_bodies.first).to include(
      "chat_id" => registered_linked.telegram_user_id,
      "parse_mode" => "HTML",
      "text" => a_string_including("<b>Reminder: upcoming meeting</b>", "<b>Budget assembly</b>", when_text, "Join online: #{online_url}",
                                   "Meeting page: #{Decidim::ResourceLocatorPresenter.new(meeting).url}")
    )
    expect(a_request(:post, url).with(body: hash_including("chat_id" => group.chat_id))).not_to have_been_made
  end

  it "uses the same link rule: no online URL when the meeting is closed" do
    meeting.update!(closed_at: Time.current)

    remind

    expect(sent_bodies.size).to eq(1)
    expect(sent_bodies.first["text"]).to include("This meeting has already ended.")
    expect(sent_bodies.first["text"]).not_to include(online_url)
  end

  it "skips registered users who no longer follow the meeting (not notified by the core)" do
    Decidim::Follow.where(followable: meeting, user: registered_linked.user).delete_all

    remind

    expect(sent_bodies).to be_empty
  end

  it "checks again in the job: nothing for a meeting unpublished after it was enqueued" do
    Decidim::Meetings::UpcomingMeetingNotificationJob.perform_now(meeting.id, Decidim::Meetings::UpcomingMeetingNotificationJob.generate_checksum(meeting))
    expect(described_class).to have_been_enqueued.with(meeting.id, contain_exactly(registered_linked.user.id, registered_linked_blocked.user.id))

    meeting.update!(published_at: nil)
    perform_enqueued_jobs(only: [described_class, Decidim::Telegram::SendMessageJob])

    expect(sent_bodies).to be_empty
  end

  it "does not remind users of a private space they no longer belong to" do
    space.update!(access_mode: :restricted)

    remind

    expect(sent_bodies).to be_empty
  end

  it "sends nothing while the bot is paused" do
    bot.update!(status: "paused")

    remind

    expect(sent_bodies).to be_empty
    expect(enqueued_jobs.pluck("job_class")).not_to include(described_class.name)
  end
end
