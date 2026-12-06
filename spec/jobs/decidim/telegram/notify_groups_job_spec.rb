# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::NotifyGroupsJob do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let(:admin) { create(:user, :admin, :confirmed, organization:) }
  let(:participant) { create(:user, :confirmed, organization:) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, :with_steps, organization:) }
  let(:component) { create(:meeting_component, participatory_space: space) }
  let!(:group) { create(:telegram_chat_link, bot:, participatory_space: space) }
  let!(:other_group) { create(:telegram_chat_link, bot:, participatory_space: space) }
  let(:url) { "https://api.telegram.org/bot#{bot.token}/sendMessage" }
  let(:message_ids) { Hash.new { |hash, chat_id| hash[chat_id] = 7000 + hash.size } }

  before do
    stub_request(:post, url).to_return do |request|
      chat_id = JSON.parse(request.body)["chat_id"]
      { status: 200, body: { ok: true, result: { message_id: message_ids[chat_id], chat: { id: chat_id } } }.to_json }
    end
  end

  def sends_to(chat_link, body = {})
    a_request(:post, url).with(body: hash_including(body.merge("chat_id" => chat_link.chat_id)))
  end

  def sent_bodies
    WebMock::RequestRegistry.instance.requested_signatures.hash.flat_map do |signature, count|
      signature.uri.to_s.end_with?("/sendMessage") ? [JSON.parse(signature.body)] * count : []
    end
  end

  def sent_text
    sent_bodies.first.fetch("text")
  end

  def expected_keyboard(meeting)
    {
      "inline_keyboard" => [
        [{ "text" => "View on the platform", "url" => Decidim::ResourceLocatorPresenter.new(meeting).url }],
        [{ "text" => "Get the link", "url" => "https://t.me/#{bot.username}?start=ml_#{meeting.id}" }]
      ]
    }
  end

  def notify(meeting)
    described_class.perform_now(meeting.to_global_id.to_s)
  end

  describe "admin PublishMeeting" do
    let(:meeting) { create(:meeting, :in_person, component:, title: { en: "Neighbourhood assembly" }, address: "Main street 1", location: { en: "Library" }) }

    it "sends one message per active group, with the meeting and the buttons" do
      perform_enqueued_jobs(only: described_class) do
        expect { Decidim::Meetings::Admin::PublishMeeting.call(meeting, admin) }.to broadcast(:ok)
      end

      meeting.reload
      when_text = "When: #{I18n.l(meeting.start_time.in_time_zone(organization.time_zone), format: :decidim_short)}"
      [group, other_group].each do |chat_link|
        expect(
          sends_to(chat_link, {
                     "parse_mode" => "HTML",
                     "text" => a_string_including("<b>New meeting</b>", "<b>Neighbourhood assembly</b>", when_text, "Type: In person", "Where: Library, Main street 1"),
                     "reply_markup" => expected_keyboard(meeting)
                   })
        ).to have_been_made.once
      end
      expect(a_request(:post, url)).to have_been_made.twice
    end

    it "has no attendance button (phase 2)" do
      perform_enqueued_jobs(only: described_class) { Decidim::Meetings::Admin::PublishMeeting.call(meeting, admin) }

      buttons = sent_bodies.flat_map { |body| body["reply_markup"]["inline_keyboard"].flatten.pluck("text") }
      expect(buttons.uniq).to contain_exactly("View on the platform", "Get the link")
    end

    it "records the outbound message with the message_id returned by the API" do
      perform_enqueued_jobs(only: described_class) { Decidim::Meetings::Admin::PublishMeeting.call(meeting, admin) }

      records = Decidim::Telegram::OutboundMessage.order(:id)
      expect(records.map { |record| [record.bot, record.chat_link, record.chat_id, record.message_id, record.resource_gid] }).to eq(
        [group, other_group].map { |chat_link| [bot, chat_link, chat_link.chat_id, message_ids[chat_link.chat_id], meeting.to_global_id.to_s] }
      )
      expect(records.first.resource).to eq(meeting)
    end

    it "escapes HTML in the title" do
      meeting.update!(title: { en: "<b>x</b> & co" })

      perform_enqueued_jobs(only: described_class) { Decidim::Meetings::Admin::PublishMeeting.call(meeting, admin) }

      expect(sent_text).to include("&lt;b&gt;x&lt;/b&gt; &amp; co")
      expect(sent_text).not_to include("<b>x</b>")
    end

    it "sends nothing for a private meeting, even if transparent" do
      meeting.update!(private_meeting: true, transparent: true)

      perform_enqueued_jobs(only: described_class) { Decidim::Meetings::Admin::PublishMeeting.call(meeting, admin) }

      expect(a_request(:post, url)).not_to have_been_made
    end
  end

  describe "participant CreateMeeting" do
    let(:iframe_access_level) { "all" }
    let(:type_of_meeting) { "online" }
    let(:form) do
      double(
        invalid?: false,
        title: "Online <i>meeting</i>",
        description: "Description",
        location: "",
        location_hints: "",
        start_time: 2.days.from_now,
        end_time: 2.days.from_now + 2.hours,
        address: "",
        latitude: nil,
        longitude: nil,
        current_user: participant,
        current_component: component,
        component:,
        current_organization: organization,
        registration_type: "on_this_platform",
        available_slots: 0,
        registration_url: nil,
        registration_terms: "Terms",
        registrations_enabled: true,
        clean_type_of_meeting: type_of_meeting,
        online_meeting_url: "https://meet.example.org/room?a=1&b=2",
        iframe_embed_type: "none",
        iframe_access_level:,
        taxonomizations: []
      )
    end

    def create_meeting
      perform_enqueued_jobs(only: described_class) do
        expect { Decidim::Meetings::CreateMeeting.call(form) }.to broadcast(:ok)
      end
      Decidim::Meetings::Meeting.last
    end

    it "sends one message per active group, with the online link of an open meeting" do
      meeting = create_meeting

      [group, other_group].each do |chat_link|
        expect(
          sends_to(chat_link, {
                     "text" => a_string_including("<b>Online &lt;i&gt;meeting&lt;/i&gt;</b>", "Type: Online", "Online: https://meet.example.org/room?a=1&amp;b=2"),
                     "reply_markup" => expected_keyboard(meeting)
                   })
        ).to have_been_made.once
      end
      expect(a_request(:post, url)).to have_been_made.twice
    end

    context "when the online meeting is only for registered participants" do
      let(:iframe_access_level) { "registered" }

      it "does not write the online URL" do
        create_meeting

        expect(a_request(:post, url)).to have_been_made.twice
        expect(sent_bodies.pluck("text")).to all(include("Type: Online"))
        expect(sent_bodies.pluck("text").join("\n")).not_to include("meet.example.org", "Online:")
      end
    end

    context "when the online meeting is for signed in participants" do
      let(:iframe_access_level) { "signed_in" }

      it "does not write the online URL" do
        create_meeting

        expect(sent_bodies.pluck("text").join("\n")).not_to include("meet.example.org")
      end
    end

    context "when the space is transparent (not open)" do
      let(:space) { create(:participatory_process, :with_steps, :transparent, organization:) }

      it "sends the meeting without the online URL" do
        create_meeting

        expect(a_request(:post, url)).to have_been_made.twice
        expect(sent_bodies.pluck("text").join("\n")).not_to include("meet.example.org")
      end
    end
  end

  describe "visibility checked in the job" do
    let(:meeting) { create(:meeting, :published, component:) }

    it "sends for a visible meeting" do
      notify(meeting)

      expect(a_request(:post, url)).to have_been_made.twice
    end

    it "does not send for a private meeting" do
      meeting.update!(private_meeting: true, transparent: false)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for a hidden meeting" do
      create(:moderation, :hidden, reportable: meeting)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for an unpublished meeting" do
      meeting.update!(published_at: nil)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for a meeting of an unpublished component" do
      component.update!(published_at: nil)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for a meeting of an unpublished space" do
      space.update!(published_at: nil)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for a meeting of a private space" do
      space.update!(access_mode: :restricted, has_members: true)
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not send for a deleted meeting" do
      gid = meeting.to_global_id.to_s
      meeting.destroy!
      described_class.perform_now(gid)

      expect(a_request(:post, url)).not_to have_been_made
    end
  end

  describe "groups" do
    let(:meeting) { create(:meeting, :published, component:) }

    it "skips inactive groups and groups with meeting notifications off" do
      group.update!(active: false)
      other_group.update!(notify_meetings: false)

      perform_enqueued_jobs(only: described_class) { notify(meeting) }

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "does not enqueue the job when no group wants the meeting" do
      group.update!(active: false)
      other_group.update!(notify_meetings: false)
      unpublished = create(:meeting, component:)

      expect { Decidim::Meetings::Admin::PublishMeeting.call(unpublished, admin) }.not_to have_enqueued_job(described_class)
    end

    it "skips groups of a paused bot" do
      bot.update!(status: "paused")
      notify(meeting)

      expect(a_request(:post, url)).not_to have_been_made
    end

    it "skips groups of other spaces" do
      create(:telegram_chat_link, bot:)
      notify(meeting)

      expect(a_request(:post, url)).to have_been_made.twice
    end

    it "reads the chat_id at send time" do
      gid = meeting.to_global_id.to_s
      group.update!(chat_id: -1_001_234_567_890)
      described_class.perform_now(gid)

      expect(a_request(:post, url).with(body: hash_including("chat_id" => -1_001_234_567_890))).to have_been_made.once
    end

    it "sends once per group when the job runs twice" do
      notify(meeting)
      notify(meeting)

      expect(a_request(:post, url)).to have_been_made.twice
      expect(Decidim::Telegram::OutboundMessage.count).to eq(2)
    end
  end

  describe "long texts" do
    let(:meeting) do
      create(:meeting, :published, :in_person, component:, title: { en: "<t>#{"a" * 5000}" }, address: "&" * 5000, location: { en: "L" * 5000 })
    end

    it "keeps the text under 4096 characters without splitting entities" do
      notify(meeting)

      text = sent_text
      expect(text.length).to be <= 4096
      expect(text).to include("&lt;t&gt;aaa", "…")
      expect(text.scan(/&[^;\s]*;?/)).to all(match(/\A&(amp|lt|gt|quot|#39);\z/))
      expect(text.scan("<b>").size).to eq(text.scan("</b>").size)
    end
  end

  describe "group upgraded to a supergroup before the migration message (400 migrate_to_chat_id)" do
    let(:meeting) { create(:meeting, :published, component:) }
    let(:old_chat_id) { group.chat_id }
    let(:new_chat_id) { -1_009_876_543_210 }
    let(:migrated_error) do
      { status: 400, body: { ok: false, error_code: 400, description: "Bad Request: group chat was upgraded to a supergroup chat", parameters: { migrate_to_chat_id: new_chat_id } }.to_json }
    end

    it "moves the same link to the new chat id and sends there once" do
      stub_request(:post, url).with(body: hash_including("chat_id" => old_chat_id)).to_return(migrated_error)

      expect { notify(meeting) }.not_to change(Decidim::Telegram::ChatLink, :count)

      expect(group.reload.chat_id).to eq(new_chat_id)
      expect(a_request(:post, url).with(body: hash_including("chat_id" => old_chat_id))).to have_been_made.once
      expect(a_request(:post, url).with(body: hash_including("chat_id" => new_chat_id))).to have_been_made.once
      expect(Decidim::Telegram::OutboundMessage.where(chat_link: group).pluck(:chat_id, :message_id)).to eq([[new_chat_id, message_ids[new_chat_id]]])
    end

    it "sends again only once, even if the new chat id answers the same error" do
      stub_request(:post, url).with(body: hash_including("chat_id" => old_chat_id)).to_return(migrated_error)
      stub_request(:post, url).with(body: hash_including("chat_id" => new_chat_id)).to_return(migrated_error)

      notify(meeting)

      expect(a_request(:post, url).with(body: hash_including("chat_id" => new_chat_id))).to have_been_made.once
      expect(Decidim::Telegram::OutboundMessage.where(chat_link: group)).to be_empty
    end

    it "does not move the link onto a chat id that already has its own link" do
      create(:telegram_chat_link, bot:, chat_id: new_chat_id)
      stub_request(:post, url).with(body: hash_including("chat_id" => old_chat_id)).to_return(migrated_error)

      notify(meeting)

      expect(group.reload.chat_id).to eq(old_chat_id)
      expect(a_request(:post, url).with(body: hash_including("chat_id" => new_chat_id))).not_to have_been_made
    end
  end

  describe "rate limits (429)" do
    let(:meeting) { create(:meeting, :published, component:) }

    before do
      stub_request(:post, url).with(body: hash_including("chat_id" => other_group.chat_id))
                              .to_return(status: 429, body: { ok: false, error_code: 429, description: "Too Many Requests: retry after 9", parameters: { retry_after: 9 } }.to_json)
                              .then.to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
    end

    it "retries after retry_after without sending again to the groups that got the message" do
      freeze_time do
        expect { notify(meeting) }.to have_enqueued_job(described_class).with(meeting.to_global_id.to_s).at(9.seconds.from_now)
      end
      expect(Decidim::Telegram::OutboundMessage.pluck(:chat_id)).to eq([group.chat_id])

      perform_enqueued_jobs(only: described_class)

      expect(sends_to(group)).to have_been_made.once
      expect(sends_to(other_group)).to have_been_made.twice
      expect(Decidim::Telegram::OutboundMessage.order(:id).pluck(:chat_id, :message_id)).to eq([[group.chat_id, message_ids[group.chat_id]], [other_group.chat_id, 99]])
    end
  end
end
