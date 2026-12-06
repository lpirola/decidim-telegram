# frozen_string_literal: true

require "spec_helper"

describe "Telegram identity link" do
  let(:organization) { create(:organization) }
  let!(:bot) { create(:telegram_bot, organization:) }
  let(:user) { create(:user, :confirmed, organization:) }
  let(:fixture) { JSON.parse(Rails.root.join("../fixtures/updates/private_start_with_payload.json").read) }
  let(:telegram_user_id) { fixture.dig("message", "from", "id") }
  let(:telegram_username) { fixture.dig("message", "from", "username") }

  before do
    stub_request(:post, %r{\Ahttps://api\.telegram\.org/bot[^/]+/sendMessage\z})
      .to_return(status: 200, body: { ok: true, result: { message_id: 99 } }.to_json)
  end

  def start_update(payload, update_id: fixture["update_id"])
    fixture.deep_dup.tap do |update|
      update["update_id"] = update_id
      update["message"]["text"] = "/start #{payload}"
    end
  end

  def deliver(update, to_bot: bot)
    perform_enqueued_jobs do
      post "/telegram/webhooks/#{to_bot.id}",
           params: update.to_json,
           headers: {
             "HOST" => to_bot.organization.host,
             "CONTENT_TYPE" => "application/json",
             "X-Telegram-Bot-Api-Secret-Token" => to_bot.webhook_secret
           }
    end
    expect(response).to have_http_status(:ok)
  end

  def generate_token(for_user: user, for_bot: bot)
    Decidim::Telegram::LinkToken.generate!(user: for_user, bot: for_bot).last
  end

  def expect_reply(text, to_bot: bot)
    expect(
      a_request(:post, "https://api.telegram.org/bot#{to_bot.token}/sendMessage").with do |request|
        body = JSON.parse(request.body)
        body["chat_id"] == telegram_user_id && body["text"].include?(text)
      end
    ).to have_been_made.once
  end

  describe "linking from the bot" do
    it "links with a valid token, answers in the chat and notifies the user" do
      raw_token = generate_token

      expect { deliver(start_update(raw_token)) }.to change(Decidim::Telegram::Account, :count).by(1)

      account = Decidim::Telegram::Account.last
      expect(account.user).to eq(user)
      expect(account.bot).to eq(bot)
      expect(account.telegram_user_id).to eq(telegram_user_id)
      expect(account.username).to eq(telegram_username)
      expect_reply("Your Telegram is linked to the Decidim user #{user.nickname}")
      expect_reply("/profiles/#{user.nickname}")

      notification = Decidim::Notification.find_by!(user:, event_name: "decidim.events.telegram.account_linked")
      title = notification.event_class_instance.notification_title
      expect(title).to include("A Telegram account was linked")
      expect(title).not_to include(telegram_username)
      expect(notification.extra.to_json).not_to include(telegram_username)
      expect(notification.extra.to_json).not_to include(telegram_user_id.to_s)
      expect(title).to include("/telegram/account")
      expect(title).to include("/desvincular")
    end

    it "does not link with an expired token" do
      raw_token = generate_token

      travel_to(Decidim::Telegram::LinkToken::TTL.from_now + 1.second) do
        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
      end

      expect_reply("This link has expired.")
      expect(Decidim::Telegram::LinkToken.last.consumed_at).to be_nil
    end

    it "does not link twice with a reused token" do
      raw_token = generate_token
      deliver(start_update(raw_token))
      Decidim::Telegram::Account.delete_all

      expect { deliver(start_update(raw_token, update_id: fixture["update_id"] + 1)) }
        .not_to change(Decidim::Telegram::Account, :count)

      expect_reply("This link was already used.")
    end

    it "does not link with a tampered token" do
      raw_token = generate_token
      tampered = raw_token.sub(/\A./) { |char| char == "A" ? "B" : "A" }

      expect { deliver(start_update(tampered)) }.not_to change(Decidim::Telegram::Account, :count)
      expect_reply("This link is not valid.")
    end

    it "does not link with a malformed token" do
      expect { deliver(start_update("<script>alert(1)</script>")) }.not_to change(Decidim::Telegram::Account, :count)
      expect_reply("This link is not valid.")
    end

    context "with a token of another organization" do
      let(:other_organization) { create(:organization) }
      let!(:other_bot) { create(:telegram_bot, organization: other_organization) }
      let(:other_user) { create(:user, :confirmed, organization: other_organization) }

      it "does not link and answers with an error" do
        raw_token = generate_token(for_user: other_user, for_bot: other_bot)

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)

        expect_reply("This link does not belong to this bot.")
        expect(Decidim::Telegram::LinkToken.lookup(raw_token).consumed_at).to be_nil
      end
    end

    context "when the user is blocked" do
      it "does not link" do
        raw_token = generate_token
        user.update!(blocked: true, blocked_at: Time.current)

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
        expect_reply("This Decidim account cannot be linked now")
      end
    end

    context "when the user was deleted" do
      it "does not link" do
        raw_token = generate_token
        user.update!(deleted_at: Time.current)

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
        expect_reply("This Decidim account cannot be linked now")
      end
    end

    context "when the user has not accepted the current terms of service" do
      it "does not link" do
        raw_token = generate_token
        user.update!(accepted_tos_version: nil)

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
        expect_reply("This Decidim account cannot be linked now")
      end
    end

    context "when the Telegram user is already linked to another Decidim user" do
      it "does not link" do
        create(:telegram_account, bot:, telegram_user_id:)
        raw_token = generate_token

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
        expect_reply("This Telegram is already linked to another Decidim account.")
      end
    end

    context "when the Decidim user is already linked to another Telegram user" do
      it "does not link" do
        create(:telegram_account, bot:, user:)
        raw_token = generate_token

        expect { deliver(start_update(raw_token)) }.not_to change(Decidim::Telegram::Account, :count)
        expect_reply("That Decidim account is already linked to another Telegram account.")
      end
    end
  end

  describe "concurrent consumption of the same token" do
    # Real concurrency needs committed rows visible to both threads. Like
    # decidim-dev's "with concurrency" context, but keeping the Rails
    # bookkeeping tables (`schema_migrations`, `ar_internal_metadata`).
    self.use_transactional_tests = false

    after do
      connection = ActiveRecord::Base.connection
      bookkeeping = [ActiveRecord::Base.schema_migrations_table_name, ActiveRecord::Base.internal_metadata_table_name]
      connection.disable_referential_integrity do
        (connection.tables - bookkeeping).each do |table_name|
          next if connection.select_value("SELECT COUNT(*) FROM #{connection.quote_table_name(table_name)}").zero?

          connection.execute("TRUNCATE #{connection.quote_table_name(table_name)} CASCADE")
        end
      end
    end

    it "links only once" do
      raw_token = generate_token
      telegram_users = [
        { "id" => 300_000_001, "username" => "first" },
        { "id" => 300_000_002, "username" => "second" }
      ]
      gate = Queue.new
      results = Queue.new

      threads = telegram_users.map do |telegram_user|
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            gate.pop
            outcome = Decidim::Telegram::LinkAccount.call(bot: Decidim::Telegram::Bot.find(bot.id), raw_token:, telegram_user:)
            results << outcome.keys.first
          end
        end
      end
      2.times { gate << :go }
      threads.each(&:join)

      outcomes = Array.new(2) { results.pop }
      expect(outcomes).to contain_exactly(:ok, :invalid)
      expect(Decidim::Telegram::Account.where(decidim_telegram_bot_id: bot.id).count).to eq(1)
    end
  end

  describe "account page" do
    let(:headers) { { "HOST" => organization.host } }
    let(:path) { "/#{I18n.locale}/telegram/account" }

    context "when signed out" do
      it "redirects to the login" do
        get(path, headers:)

        expect(response).to redirect_to(%r{/users/sign_in})
      end

      it "does not generate tokens" do
        expect { post("#{path}/link", headers:) }.not_to change(Decidim::Telegram::LinkToken, :count)
        expect(response).to redirect_to(%r{/users/sign_in})
      end

      it "does not unlink" do
        create(:telegram_account, bot:, user:)

        expect { delete(path, headers:) }.not_to change(Decidim::Telegram::Account, :count)
      end
    end

    context "when signed in" do
      before { login_as user, scope: :user }

      it "shows the account is not linked" do
        get(path, headers:)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Your account is not linked to Telegram.")
      end

      it "generates a single-use deep link of at most 64 chars of payload" do
        expect { post("#{path}/link", headers:) }.to change(Decidim::Telegram::LinkToken, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response.headers["Cache-Control"]).to include("no-store")
        deep_link = response.body[%r{https://t\.me/#{bot.username}\?start=([A-Za-z0-9_-]+)}]
        payload = deep_link.split("start=").last
        expect(payload.length).to be <= 64
        token = Decidim::Telegram::LinkToken.last
        expect(token.token_digest).to eq(Digest::SHA256.hexdigest(payload))
        expect(token.user).to eq(user)
        expect(token.expires_at).to be_within(5.seconds).of(15.minutes.from_now)
        expect(response.body).not_to include(token.token_digest)
      end

      it "keeps only the newest link valid" do
        first = generate_token
        post("#{path}/link", headers:)

        expect(Decidim::Telegram::LinkToken.lookup(first)).to be_nil
      end

      it "unlinks only the current user" do
        create(:telegram_account, bot:, user:)
        other = create(:telegram_account, bot:)

        expect { delete(path, headers:) }.to change(Decidim::Telegram::Account, :count).by(-1)
        expect(Decidim::Telegram::Account.where(user:)).to be_empty
        expect(Decidim::Telegram::Account.exists?(other.id)).to be(true)
      end

      it "asks for confirmation before unlinking (Decidim's data-confirm)" do
        create(:telegram_account, bot:, user:)

        get(path, headers:)

        expect(response.body).to include('data-confirm="Unlink your Telegram account?')
        expect(response.body).not_to include("data-turbo-confirm")
      end

      it "does not show the Telegram account of another organization" do
        other_bot = create(:telegram_bot, organization: create(:organization))
        create(:telegram_account, bot: other_bot, username: "other_org_user")

        get(path, headers:)

        expect(response.body).not_to include("other_org_user")
      end

      context "when the bot is not active" do
        let!(:bot) { create(:telegram_bot, :paused, organization:) }

        it "does not generate tokens" do
          expect { post("#{path}/link", headers:) }.not_to change(Decidim::Telegram::LinkToken, :count)
          expect(flash[:alert]).to eq("Telegram is not available in this organization.")
        end
      end
    end

    context "when signed in as an unconfirmed user" do
      let(:user) { create(:user, organization:) }

      before { login_as user, scope: :user }

      it "does not generate tokens" do
        expect { post("#{path}/link", headers:) }.not_to change(Decidim::Telegram::LinkToken, :count)
      end
    end
  end
end
