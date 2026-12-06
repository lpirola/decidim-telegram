# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::MeetingLink do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, :with_steps, organization:) }
  let(:component) { create(:meeting_component, participatory_space: space) }
  let(:online_url) { "https://meet.example.org/room?a=1&b=2" }
  let(:escaped_online_url) { "https://meet.example.org/room?a=1&amp;b=2" }
  let(:meeting) do
    create(:meeting, :published, :online, :registered_iframe_access_level, component:, title: { en: "Budget <b>assembly</b>" }, online_meeting_url: online_url)
  end
  let(:user) { create(:user, :confirmed, organization:) }
  let(:account) { create(:telegram_account, bot:, user:, telegram_user_id: payload.dig("message", "from", "id")) }
  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/private_start_with_payload.json").read) }
  let(:chat_id) { payload.dig("message", "chat", "id") }
  let(:url) { "https://api.telegram.org/bot#{bot.token}/sendMessage" }

  before do
    stub_request(:post, url).to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def start(text)
    payload["message"]["text"] = text
    inbound_update = create(:telegram_inbound_update, bot:, payload:, update_id: payload["update_id"])
    perform_enqueued_jobs { Decidim::Telegram::UpdateRouter.new(inbound_update).call }
  end

  def get_link(meeting_id = meeting.id)
    start("/start ml_#{meeting_id}")
  end

  def sent_bodies
    WebMock::RequestRegistry.instance.requested_signatures.hash.flat_map do |signature, count|
      signature.uri.to_s.end_with?("/sendMessage") ? [JSON.parse(signature.body)] * count : []
    end
  end

  # The single reply: private chat, HTML parse mode.
  def reply
    expect(sent_bodies.size).to eq(1)
    body = sent_bodies.first
    expect(body).to include("chat_id" => chat_id, "parse_mode" => "HTML")
    body.fetch("text")
  end

  def page_url(resource = meeting)
    Decidim::ResourceLocatorPresenter.new(resource).url
  end

  def not_found
    "Meeting not found."
  end

  describe "routing" do
    let(:router) do
      payload["message"]["text"] = "/start ml_#{meeting.id}"
      Decidim::Telegram::UpdateRouter.new(create(:telegram_inbound_update, bot:, payload:, update_id: payload["update_id"]))
    end

    it "is registered in the router" do
      expect(Decidim::Telegram::UpdateRouter.handlers[:meeting_link]).to eq(Decidim::Telegram::Handlers::MeetingLink)
    end

    it "takes /start ml_<id> instead of the identity link handler, whatever the order" do
      expect(Decidim::Telegram::Handlers::MeetingLink.handles?(router.context)).to be(true)
      expect(Decidim::Telegram::Handlers::Start.handles?(router.context)).to be(false)
    end

    it "accepts only ml_ followed by digits" do
      expect(described_class.payload?("ml_12")).to be(true)
      %w(ml_ ml_12a ml_-1 xml_12 ML_12 ml_1234567890123456789).each do |payload|
        expect(described_class.payload?(payload)).to be(false), payload
      end
    end
  end

  context "with an online meeting for registered participants" do
    before { account }

    it "does not give the online URL to a linked user who is not registered" do
      get_link

      text = reply
      expect(text).to include("<b>Meeting link</b>", "<b>Budget &lt;b&gt;assembly&lt;/b&gt;</b>", "only for people registered", "Meeting page: #{page_url}")
      expect(text).not_to include("meet.example.org")
    end

    it "gives the online URL to a linked, registered user" do
      create(:registration, meeting:, user:)

      get_link

      text = reply
      when_text = "When: #{I18n.l(meeting.start_time.in_time_zone(organization.time_zone), format: :decidim_short)}"
      expect(text).to include("Join online: #{escaped_online_url}", when_text, "Meeting page: #{page_url}")
      expect(text).not_to include("only for people registered")
    end

    it "does not give the online URL once the meeting is closed" do
      create(:registration, meeting:, user:)
      meeting.update!(closed_at: Time.current)

      get_link

      expect(reply).to include("This meeting has already ended.", "Meeting page: #{page_url}")
      expect(reply).not_to include("meet.example.org")
    end

    it "does not give the online URL once the meeting is withdrawn" do
      create(:registration, meeting:, user:)
      meeting.update!(withdrawn_at: Time.current)

      get_link

      expect(reply).to include("This meeting was withdrawn.")
      expect(reply).not_to include("meet.example.org")
    end

    it "says the link is not available when the online meeting has no URL" do
      create(:registration, meeting:, user:)
      meeting.update!(online_meeting_url: "")

      get_link

      expect(reply).to include("The online link is not available yet.", "Meeting page: #{page_url}")
    end
  end

  context "with an online meeting for signed-in participants" do
    let(:meeting) { create(:meeting, :published, :online, :signed_in_iframe_access_level, component:, online_meeting_url: online_url) }

    it "gives the online URL to a linked user" do
      account
      get_link

      expect(reply).to include("Join online: #{escaped_online_url}")
    end

    it "gives no URL to an unlinked Telegram user, only how to link" do
      get_link

      text = reply
      expect(text).to include("link your Telegram to your Decidim account first", "/telegram/account")
      expect(text).not_to include("meet.example.org", page_url)
      expect(Decidim::Telegram::Account.count).to eq(0)
    end

    it "gives no URL to a blocked linked user" do
      account
      user.update!(blocked: true, blocked_at: Time.current)

      get_link

      text = reply
      expect(text).to include("cannot act through Telegram right now", "/telegram/account")
      expect(text).not_to include("meet.example.org", page_url)
    end
  end

  context "with an in-person meeting" do
    let(:meeting) do
      create(:meeting, :published, :in_person, component:, address: "Main street 1 & 2", location: { en: "Library" }, online_meeting_url: online_url)
    end

    it "gives the address and the meeting page, never an online URL" do
      account
      create(:registration, meeting:, user:)

      get_link

      text = reply
      expect(text).to include("Where: Library, Main street 1 &amp; 2", "Meeting page: #{page_url}")
      expect(text).not_to include("meet.example.org", "Join online")
    end
  end

  context "with a hybrid meeting open to everyone" do
    let(:meeting) { create(:meeting, :published, :hybrid, component:, address: "Main street 1", location: { en: "Library" }, online_meeting_url: online_url) }

    it "gives the address and the online URL" do
      account
      get_link

      expect(reply).to include("Where: Library, Main street 1", "Join online: #{escaped_online_url}")
    end
  end

  describe "meetings the user cannot see" do
    before do
      account
      create(:registration, meeting:, user:)
    end

    it "does not find a meeting of another organization" do
      other_meeting = create(:meeting, :published, :online, online_meeting_url: online_url)

      get_link(other_meeting.id)

      expect(reply).to include(not_found)
      expect(reply).not_to include("meet.example.org")
    end

    it "answers an unknown id like a meeting of another organization" do
      get_link(Decidim::Meetings::Meeting.maximum(:id).to_i + 1000)

      expect(reply).to include(not_found)
    end

    it "does not give the URL of a meeting unpublished after the notification" do
      meeting.update!(published_at: nil)

      get_link

      expect(reply).to include(not_found)
      expect(reply).not_to include("meet.example.org")
    end

    it "does not give the URL of a hidden meeting" do
      create(:moderation, reportable: meeting, hidden_at: Time.current)

      get_link

      expect(reply).to include(not_found)
    end

    it "does not give the URL of a trashed meeting" do
      meeting.update!(deleted_at: Time.current)

      get_link

      expect(reply).to include(not_found)
    end

    it "does not give the URL when the component is unpublished" do
      component.update!(published_at: nil)

      get_link

      expect(reply).to include(not_found)
    end

    it "does not give the URL when the space is unpublished" do
      space.update!(published_at: nil)

      get_link

      expect(reply).to include(not_found)
    end

    context "with a private (restricted) space" do
      let(:space) { create(:participatory_process, :with_steps, :restricted, organization:) }

      it "does not find the meeting for a non-member" do
        get_link

        expect(reply).to include(not_found)
        expect(reply).not_to include("meet.example.org")
      end

      it "gives the URL to a member" do
        create(:member, participatory_space: space, user:)

        get_link

        expect(reply).to include("Join online: #{escaped_online_url}")
      end
    end

    context "with a private, non-transparent meeting" do
      before { meeting.update!(private_meeting: true, transparent: false) }

      it "does not find it for a user who cannot see it" do
        Decidim::Meetings::Registration.where(meeting:, user:).delete_all

        get_link

        expect(reply).to include(not_found)
      end

      it "gives the URL to a registered user, who can see it" do
        get_link

        expect(reply).to include("Join online: #{escaped_online_url}")
      end
    end
  end

  it "does not answer /start ml_<id> in a group" do
    account
    group_payload = JSON.parse(Rails.root.join("../fixtures/updates/group_start_with_payload.json").read)
    group_payload["message"]["text"] = "/start ml_#{meeting.id}"
    inbound_update = create(:telegram_inbound_update, bot:, payload: group_payload, update_id: group_payload["update_id"])
    context = Decidim::Telegram::UpdateRouter.new(inbound_update).context

    expect(Decidim::Telegram::Handlers::MeetingLink.handles?(context)).to be(false)
  end

  it "still links the identity with a T2 token" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last

    start("/start #{raw_token}")

    expect(Decidim::Telegram::Account.find_by(bot:, telegram_user_id: chat_id).user).to eq(user)
    expect(sent_bodies.first["text"]).to include("linked to the Decidim user #{user.nickname}")
  end
end
