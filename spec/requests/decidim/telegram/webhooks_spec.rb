# frozen_string_literal: true

require "spec_helper"

describe "Telegram webhook" do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:fixture) { Rails.root.join("../fixtures/updates/private_message.json").read }
  let(:update) { JSON.parse(fixture) }
  let(:secret) { bot.webhook_secret }
  let(:path) { "/telegram/webhooks/#{bot.id}" }
  let(:headers) do
    {
      "HOST" => organization.host,
      "CONTENT_TYPE" => "application/json",
      "X-Telegram-Bot-Api-Secret-Token" => secret
    }
  end

  def deliver(body = update.to_json, request_headers = headers, to: path)
    post to, params: body, headers: request_headers
  end

  it "has a route without locale" do
    expect(Decidim::Core::Engine.routes.url_helpers.telegram_webhook_path(bot_id: 1)).to eq("/telegram/webhooks/1")
  end

  context "with the right secret header" do
    it "returns 200, stores one update and enqueues its processing" do
      expect { deliver }.to change(Decidim::Telegram::InboundUpdate, :count).by(1)

      expect(response).to have_http_status(:ok)
      inbound = Decidim::Telegram::InboundUpdate.last
      expect(inbound.bot).to eq(bot)
      expect(inbound.update_id).to eq(update["update_id"])
      expect(inbound.payload).to eq(update)
      expect(inbound.processed_at).to be_nil
      expect(Decidim::Telegram::ProcessInboundUpdateJob).to have_been_enqueued.with(inbound.id)
    end

    it "does not route the update inside the request (answers before processing)" do
      expect(Decidim::Telegram::UpdateRouter).not_to receive(:new)

      deliver

      expect(response).to have_http_status(:ok)
    end
  end

  context "with a wrong secret header" do
    let(:headers) { super().merge("X-Telegram-Bot-Api-Secret-Token" => "wrong-secret") }

    it "returns 401 and stores nothing" do
      expect { deliver }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:unauthorized)
      expect(Decidim::Telegram::ProcessInboundUpdateJob).not_to have_been_enqueued
    end
  end

  context "without the secret header" do
    let(:headers) { super().except("X-Telegram-Bot-Api-Secret-Token") }

    it "returns 401 and stores nothing" do
      expect { deliver }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  context "when the bot has no secret yet (draft)" do
    let(:bot) { create(:telegram_bot, :draft, organization:) }
    let(:secret) { "" }

    it "returns 401 and stores nothing" do
      expect { deliver }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  context "with an unknown bot" do
    it "returns 401" do
      deliver(to: "/telegram/webhooks/#{bot.id + 1000}")
      expect(response).to have_http_status(:unauthorized)
    end
  end

  context "when the same update_id is delivered twice" do
    it "stores a single record and enqueues a single job" do
      expect do
        deliver
        deliver
      end.to change(Decidim::Telegram::InboundUpdate, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(Decidim::Telegram::ProcessInboundUpdateJob).to have_been_enqueued.exactly(:once)
    end

    it "routes the update only once end to end" do
      router = instance_double(Decidim::Telegram::UpdateRouter, call: nil)
      allow(Decidim::Telegram::UpdateRouter).to receive(:new).and_return(router)

      perform_enqueued_jobs do
        deliver
        deliver
      end

      expect(router).to have_received(:call).once
      expect(Decidim::Telegram::InboundUpdate.sole.processed_at).to be_present
    end
  end

  context "when the bot is paused" do
    let(:bot) { create(:telegram_bot, :paused, organization:) }

    it "returns 200 and stores nothing" do
      expect { deliver }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:ok)
      expect(Decidim::Telegram::ProcessInboundUpdateJob).not_to have_been_enqueued
    end
  end

  context "with a malformed body" do
    it "returns 400 and stores nothing" do
      expect { deliver("not json") }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:bad_request)
    end

    it "returns 400 without update_id" do
      expect { deliver({ message: {} }.to_json) }.not_to change(Decidim::Telegram::InboundUpdate, :count)
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe "organization boundaries" do
    let(:other_organization) { create(:organization) }
    let!(:other_bot) { create(:telegram_bot, organization: other_organization) }

    it "does not accept this bot's secret on the bot of another organization" do
      expect do
        deliver(update.to_json, headers.merge("HOST" => other_organization.host), to: "/telegram/webhooks/#{other_bot.id}")
      end.not_to change(Decidim::Telegram::InboundUpdate, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it "does not accept the other bot's secret on this bot" do
      expect do
        deliver(update.to_json, headers.merge("X-Telegram-Bot-Api-Secret-Token" => other_bot.webhook_secret))
      end.not_to change(Decidim::Telegram::InboundUpdate, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it "does not accept a bot through the host of another organization" do
      expect do
        deliver(update.to_json, headers.merge("HOST" => other_organization.host))
      end.not_to change(Decidim::Telegram::InboundUpdate, :count)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "is not a session controller" do
    expect(Decidim::Telegram::WebhooksController.ancestors).to include(ActionController::API)
    expect(Decidim::Telegram::WebhooksController.ancestors).not_to include(ActionController::RequestForgeryProtection)
  end
end
