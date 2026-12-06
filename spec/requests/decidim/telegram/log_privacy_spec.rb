# frozen_string_literal: true

require "spec_helper"

# `.ai/security.md` §5: no tokens nor personal data in logs. The webhook logs
# its JSON body as `Parameters:` and ActiveJob logs job arguments (the core
# event, notification and mailer jobs included), so both are captured here
# and searched for the link token, the Telegram name, username and id, and
# the online meeting URL.
#
# The log is captured at `info`, the production level: at `debug` Rails also
# logs every SQL statement, including the stored raw update.
describe "Telegram log privacy" do
  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let!(:bot) { create(:telegram_bot, organization:) }
  let(:user) { create(:user, :confirmed, organization:) }
  let(:fixture) { JSON.parse(Rails.root.join("../fixtures/updates/private_start_with_payload.json").read) }
  let(:first_name) { fixture.dig("message", "from", "first_name") }
  let(:telegram_user_id) { fixture.dig("message", "from", "id") }
  let(:telegram_username) { fixture.dig("message", "from", "username") }

  before do
    stub_request(:post, %r{\Ahttps://api\.telegram\.org/bot[^/]+/sendMessage\z})
      .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def capture_log
    io = StringIO.new
    logger = ActiveSupport::Logger.new(io)
    logger.level = :info
    Rails.logger.broadcast_to(logger)
    yield
    io.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  def expect_no_telegram_identity(log)
    expect(log).not_to include(first_name)
    expect(log).not_to include(telegram_username)
    expect(log).not_to include(telegram_user_id.to_s)
  end

  def deliver(text, update_id: fixture["update_id"])
    update = fixture.deep_dup.tap do |payload|
      payload["update_id"] = update_id
      payload["message"]["text"] = text
    end
    perform_enqueued_jobs do
      post "/telegram/webhooks/#{bot.id}",
           params: update.to_json,
           headers: {
             "HOST" => organization.host,
             "CONTENT_TYPE" => "application/json",
             "X-Telegram-Bot-Api-Secret-Token" => bot.webhook_secret
           }
    end
    expect(response).to have_http_status(:ok)
  end

  it "keeps the link token and the Telegram name out of the webhook and job logs" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last

    log = capture_log { deliver("/start #{raw_token}") }

    expect(Decidim::Telegram::Account.find_by(bot:, user:)).to be_present
    expect(log).to include("Parameters:")
    expect(log).to include("[FILTERED]")
    expect(log).to include("Decidim::Telegram::SendMessageJob")
    expect(log).not_to include(raw_token)
    expect(log).not_to include(user.nickname)
    expect_no_telegram_identity(log)
  end

  # B4: the "account linked" notification goes through the core event jobs,
  # which log their arguments (the event `extra` included) at `info`.
  it "keeps the Telegram identity out of the logs in the whole link flow, core notification and e-mail jobs included" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last

    log = capture_log do
      deliver("/start #{raw_token}", update_id: 1)
      deliver("/perfil", update_id: 2)
      deliver("/desvincular", update_id: 3)
    end

    expect(Decidim::Notification.where(user:, event_name: Decidim::Telegram::LinkAccount::EVENT_NAME).count).to eq(1)
    expect(Decidim::Telegram::Account.where(bot:)).to be_empty
    %w(Decidim::EventPublisherJob Decidim::NotificationGeneratorForRecipientJob Decidim::EmailNotificationGeneratorJob ActionMailer::MailDeliveryJob).each do |job|
      expect(log).to include("Performing #{job}")
    end
    expect(log).not_to include(raw_token)
    expect_no_telegram_identity(log)
  end

  it "keeps the Telegram identity out of the logs when unlinking from the web" do
    create(:telegram_account, bot:, user:, telegram_user_id:, username: telegram_username)
    login_as user, scope: :user

    log = capture_log do
      get("/#{I18n.locale}/telegram/account", headers: { "HOST" => organization.host })
      expect(response.body).to include("@#{telegram_username}")
      delete("/#{I18n.locale}/telegram/account", headers: { "HOST" => organization.host })
    end

    expect(Decidim::Telegram::Account.where(bot:)).to be_empty
    expect_no_telegram_identity(log)
  end

  it "keeps the update out of the logs even when the bot is paused (nothing stored)" do
    raw_token = Decidim::Telegram::LinkToken.generate!(user:, bot:).last
    bot.update!(status: "paused")

    log = capture_log { deliver("/start #{raw_token}") }

    expect(Decidim::Telegram::InboundUpdate.count).to eq(0)
    expect(log).not_to include(raw_token)
    expect_no_telegram_identity(log)
  end

  # N12: the webhook logs no key of the body but `update_id`, whatever the
  # update type (also types outside the default `allowed_updates` and keys
  # Telegram may add later), and the rest of the app keeps its log filter.
  describe "updates of any type" do
    let(:update) do
      {
        "update_id" => 900_000_777,
        "chat_join_request" => { "from" => { "id" => telegram_user_id, "username" => telegram_username }, "bio" => "n12-bio-text" },
        "message_reaction" => { "user" => { "first_name" => first_name }, "new_reaction" => [{ "emoji" => "n12-emoji" }] },
        "some_future_type" => { "text" => "n12-future-text" }
      }
    end

    it "keeps every value of the update out of the webhook log" do
      log = capture_log do
        post "/telegram/webhooks/#{bot.id}",
             params: update.to_json,
             headers: {
               "HOST" => organization.host,
               "CONTENT_TYPE" => "application/json",
               "X-Telegram-Bot-Api-Secret-Token" => bot.webhook_secret
             }
      end

      expect(response).to have_http_status(:ok)
      expect(Decidim::Telegram::InboundUpdate.find_by(bot:, update_id: 900_000_777).payload).to include("some_future_type")
      expect(log).to include("Parameters:", "[FILTERED]", "900000777")
      expect(log).not_to include("n12-bio-text")
      expect(log).not_to include("n12-emoji")
      expect(log).not_to include("n12-future-text")
      expect_no_telegram_identity(log)
    end

    it "does not change the log filter of the rest of the app" do
      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

      filtered = filter.filter("message" => { "body" => "hello" }, "callback_query" => "q", "token" => "s3cret")

      expect(filtered["message"]).to eq("body" => "hello")
      expect(filtered["callback_query"]).to eq("q")
      expect(filtered["token"]).to eq("[FILTERED]")
    end
  end

  describe "online meeting URL" do
    let(:space) { create(:participatory_process, :with_steps, organization:) }
    let(:component) { create(:meeting_component, participatory_space: space) }
    let(:online_url) { "https://meet.example.org/room?pwd=s3cret" }
    let(:meeting) do
      create(:meeting, :published, :online, :registered_iframe_access_level, component:, online_meeting_url: online_url, start_time: 1.day.from_now)
    end

    before do
      create(:telegram_account, bot:, user:, telegram_user_id:)
      create(:registration, meeting:, user:)
    end

    it "sends the URL to the chat of a registered user but not to the log" do
      log = capture_log { deliver("/start ml_#{meeting.id}") }

      expect(
        a_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage").with { |request| JSON.parse(request.body)["text"].include?(online_url) }
      ).to have_been_made.once
      expect(log).to include("Decidim::Telegram::SendMessageJob")
      expect(log).not_to include(online_url)
      expect(log).not_to include(telegram_user_id.to_s)
    end

    it "keeps the URL and the users out of the reminder job logs" do
      log = capture_log do
        perform_enqueued_jobs { Decidim::Telegram::UpcomingMeetingReminderJob.perform_later(meeting.id, [user.id]) }
      end

      expect(
        a_request(:post, "https://api.telegram.org/bot#{bot.token}/sendMessage").with { |request| JSON.parse(request.body)["text"].include?(online_url) }
      ).to have_been_made.once
      expect(log).to include("Decidim::Telegram::UpcomingMeetingReminderJob")
      expect(log).not_to include(online_url)
      expect(log).not_to include(telegram_user_id.to_s)
    end
  end
end
