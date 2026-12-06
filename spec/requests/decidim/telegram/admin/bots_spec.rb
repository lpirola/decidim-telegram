# frozen_string_literal: true

require "spec_helper"

describe "Admin manages the Telegram bot" do
  let(:organization) { create(:organization) }
  let(:admin) { create(:user, :admin, :confirmed, organization:) }
  let(:headers) { { "HOST" => organization.host } }
  let(:base) { "/#{I18n.locale}/admin/telegram/bots" }
  let(:api) { "https://api.telegram.org" }
  let(:token) { "123456:AAH-valid_token" }

  before { login_as admin, scope: :user }

  def telegram_ok(result)
    { status: 200, body: { ok: true, result: }.to_json, headers: { "Content-Type" => "application/json" } }
  end

  describe "listing" do
    it "shows the empty state" do
      get(base, headers:)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("This organization has no Telegram bot yet.")
    end

    it "shows the bot without its credentials" do
      bot = create(:telegram_bot, organization:)

      get(base, headers:)

      expect(response.body).to include("@#{bot.username}")
      expect(response.body).not_to include(bot.token)
      expect(response.body).not_to include(bot.webhook_secret)
    end

    it "escapes the username" do
      bot = create(:telegram_bot, organization:)
      bot.update_column(:username, "<script>alert(1)</script>") # rubocop:disable Rails/SkipsModelValidations

      get(base, headers:)

      expect(response.body).not_to include("<script>alert(1)</script>")
      expect(response.body).to include("&lt;script&gt;alert(1)&lt;/script&gt;")
    end
  end

  describe "creating" do
    it "renders the form" do
      get("#{base}/new", headers:)

      expect(response).to have_http_status(:ok)
    end

    it "creates a draft bot with the token encrypted" do
      expect do
        post base, params: { bot: { username: "@city_bot", token: } }, headers:
      end.to change(Decidim::Telegram::Bot, :count).by(1)

      expect(response).to redirect_to(base)
      bot = Decidim::Telegram::Bot.last
      expect(bot.organization).to eq(organization)
      expect(bot.username).to eq("city_bot")
      expect(bot.token).to eq(token)
      expect(bot.read_attribute_before_type_cast(:token)).not_to include(token)
      expect(bot).to be_draft
    end

    it "logs the action without credentials" do
      post(base, params: { bot: { username: "city_bot", token: } }, headers:)

      log = Decidim::ActionLog.where(resource_type: "Decidim::Telegram::Bot").last
      expect(log.action).to eq("create")
      expect(log.user).to eq(admin)
      expect(log.version_id).to be_nil
      expect(log.extra.to_json).not_to include(token)
    end

    it "rejects an invalid username or token" do
      expect do
        post base, params: { bot: { username: "x", token: "nope" } }, headers:
      end.not_to change(Decidim::Telegram::Bot, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "allows a single bot per organization" do
      create(:telegram_bot, organization:)

      expect do
        post base, params: { bot: { username: "second_bot", token: } }, headers:
      end.not_to change(Decidim::Telegram::Bot, :count)
    end
  end

  describe "editing" do
    let!(:bot) { create(:telegram_bot, organization:, token:) }

    it "does not prefill the token" do
      get("#{base}/#{bot.id}/edit", headers:)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(token)
    end

    it "keeps the token and the active webhook when submitted blank with the same username" do
      patch("#{base}/#{bot.id}", params: { bot: { username: bot.username.upcase, token: "" } }, headers:)

      expect(response).to redirect_to(base)
      bot.reload
      expect(bot.token).to eq(token)
      expect(bot).to be_active
      expect(bot.webhook_secret).to be_present
    end

    # N7: the deep links are built from the username, so an active bot must
    # never point at another bot. The new username is checked with getMe
    # when the webhook is registered again.
    it "moves the bot back to draft when the username changes, even with a blank token" do
      get_me = stub_request(:post, "#{api}/bot#{token}/getMe")

      patch("#{base}/#{bot.id}", params: { bot: { username: "someone_elses_bot", token: "" } }, headers:)

      expect(response).to redirect_to(base)
      expect(get_me).not_to have_been_requested
      bot.reload
      expect(bot.username).to eq("someone_elses_bot")
      expect(bot.token).to eq(token)
      expect(bot).to be_draft
      expect(bot.webhook_secret).to be_nil
      expect(bot.webhook_registered_at).to be_nil
    end

    it "moves the bot back to draft when the token changes" do
      patch("#{base}/#{bot.id}", params: { bot: { username: bot.username, token: "999:AAnew" } }, headers:)

      bot.reload
      expect(bot.token).to eq("999:AAnew")
      expect(bot).to be_draft
      expect(bot.webhook_secret).to be_nil
    end
  end

  describe "testing the connection" do
    let!(:bot) { create(:telegram_bot, organization:, username: "city_bot", token:) }

    it "calls getMe and reports success" do
      stub = stub_request(:post, "#{api}/bot#{token}/getMe").to_return(telegram_ok({ id: 1, is_bot: true, username: "city_bot" }))

      post("#{base}/#{bot.id}/test_connection", headers:)

      expect(stub).to have_been_requested
      expect(flash[:notice]).to include("@city_bot")
    end

    it "reports a token of another bot" do
      stub_request(:post, "#{api}/bot#{token}/getMe").to_return(telegram_ok({ id: 1, is_bot: true, username: "other_bot" }))

      post("#{base}/#{bot.id}/test_connection", headers:)

      expect(flash[:alert]).to include("@other_bot")
    end

    it "reports an API error without leaking the token" do
      stub_request(:post, "#{api}/bot#{token}/getMe").to_return(status: 401, body: { ok: false, error_code: 401, description: "Unauthorized" }.to_json)

      post("#{base}/#{bot.id}/test_connection", headers:)

      expect(flash[:alert]).to include("Unauthorized")
      expect(flash[:alert]).not_to include(token)
    end
  end

  describe "registering the webhook" do
    let!(:bot) { create(:telegram_bot, :draft, organization:, token:) }
    let(:get_me_username) { bot.username }
    let!(:get_me) { stub_request(:post, "#{api}/bot#{token}/getMe").to_return(telegram_ok({ id: 1, is_bot: true, username: get_me_username })) }

    context "when the token belongs to another bot than the configured username" do
      let(:get_me_username) { "someone_elses_bot" }

      it "refuses: no setWebhook, the bot stays a draft without secret" do
        set_webhook = stub_request(:post, "#{api}/bot#{token}/setWebhook").to_return(telegram_ok(true))

        post("#{base}/#{bot.id}/register_webhook", headers:)

        expect(get_me).to have_been_requested
        expect(set_webhook).not_to have_been_requested
        expect(flash[:alert]).to include("@someone_elses_bot")
        bot.reload
        expect(bot).to be_draft
        expect(bot.webhook_secret).to be_nil
      end
    end

    it "accepts the username in another letter case" do
      bot.update!(username: bot.username.upcase)
      stub_request(:post, "#{api}/bot#{token}/setWebhook").to_return(telegram_ok(true))

      post("#{base}/#{bot.id}/register_webhook", headers:)

      expect(bot.reload).to be_active
    end

    it "sends url and a generated secret_token, stores the secret and activates the bot" do
      sent_secret = nil
      stub = stub_request(:post, "#{api}/bot#{token}/setWebhook").with do |request|
        body = JSON.parse(request.body)
        sent_secret = body["secret_token"]
        body["url"] == "https://#{organization.host}/telegram/webhooks/#{bot.id}" &&
          sent_secret.match?(/\A[A-Za-z0-9_-]{32,256}\z/) &&
          body["allowed_updates"] == %w(message callback_query my_chat_member)
      end.to_return(telegram_ok(true))

      post("#{base}/#{bot.id}/register_webhook", headers:)

      expect(stub).to have_been_requested
      expect(response).to redirect_to(base)
      bot.reload
      expect(bot.webhook_secret).to eq(sent_secret)
      expect(bot).to be_active
      expect(bot.webhook_registered_at).to be_present

      log = Decidim::ActionLog.where(resource_type: "Decidim::Telegram::Bot", action: "register_webhook").sole
      expect(log.extra.to_json).not_to include(sent_secret)
      expect(log.extra.to_json).not_to include(token)
    end

    it "keeps the bot unchanged when Telegram refuses" do
      stub_request(:post, "#{api}/bot#{token}/setWebhook")
        .to_return(status: 400, body: { ok: false, error_code: 400, description: "Bad Request: bad webhook" }.to_json)

      post("#{base}/#{bot.id}/register_webhook", headers:)

      expect(flash[:alert]).to include("bad webhook")
      bot.reload
      expect(bot).to be_draft
      expect(bot.webhook_secret).to be_nil
    end
  end

  describe "pausing and resuming" do
    let!(:bot) { create(:telegram_bot, organization:) }

    it "pauses an active bot and resumes it, re-enqueueing unprocessed updates" do
      post("#{base}/#{bot.id}/pause", headers:)
      expect(bot.reload).to be_paused

      pending_update = create(:telegram_inbound_update, bot:)
      create(:telegram_inbound_update, bot:, processed_at: Time.current)

      post("#{base}/#{bot.id}/resume", headers:)
      expect(bot.reload).to be_active
      expect(Decidim::Telegram::ProcessInboundUpdateJob).to have_been_enqueued.exactly(:once).with(pending_update.id)
      expect(Decidim::ActionLog.where(resource_type: "Decidim::Telegram::Bot").pluck(:action)).to include("pause", "resume")
    end

    it "does not pause a draft bot" do
      bot.update!(status: "draft")

      post("#{base}/#{bot.id}/pause", headers:)

      expect(bot.reload).to be_draft
    end
  end

  describe "access control" do
    let!(:bot) { create(:telegram_bot, :draft, organization:) }

    shared_examples "denied" do
      it "cannot list, create, edit nor act on the bot" do
        get(base, headers:)
        expect(response).to redirect_to("/admin/").or redirect_to("/").or have_http_status(:found)
        expect(response.body).not_to include(bot.username)

        expect do
          post base, params: { bot: { username: "hacker_bot", token: } }, headers:
        end.not_to change(Decidim::Telegram::Bot, :count)

        patch("#{base}/#{bot.id}", params: { bot: { username: "hacked_bot", token: "" } }, headers:)
        expect(bot.reload.username).not_to eq("hacked_bot")

        post("#{base}/#{bot.id}/register_webhook", headers:)
        expect(a_request(:post, /api\.telegram\.org/)).not_to have_been_made
        expect(bot.reload).to be_draft
      end
    end

    context "with a participant" do
      before { login_as create(:user, :confirmed, organization:), scope: :user }

      it_behaves_like "denied"
    end

    context "with a participatory space admin" do
      before do
        space = create(:participatory_process, organization:)
        space_admin = create(:process_admin, :confirmed, participatory_process: space)
        login_as space_admin, scope: :user
      end

      it_behaves_like "denied"
    end

    context "with an admin of another organization" do
      before do
        logout(:user)
        login_as create(:user, :admin, :confirmed, organization: create(:organization)), scope: :user
      end

      it_behaves_like "denied"
    end

    context "with an admin reaching a bot of another organization" do
      let(:other_bot) { create(:telegram_bot, organization: create(:organization)) }

      it "returns 404 on edit" do
        get("#{base}/#{other_bot.id}/edit", headers:)

        expect(response).to have_http_status(:not_found)
      end

      it "returns 404 on actions and does not touch it" do
        post("#{base}/#{other_bot.id}/pause", headers:)

        expect(response).to have_http_status(:not_found)
        expect(other_bot.reload).to be_active
      end
    end

    context "when signed out" do
      before { logout(:user) }

      it "redirects and does not create" do
        expect do
          post base, params: { bot: { username: "anon_bot", token: } }, headers:
        end.not_to change(Decidim::Telegram::Bot, :count)
        expect(response).to have_http_status(:found)
      end
    end
  end
end
