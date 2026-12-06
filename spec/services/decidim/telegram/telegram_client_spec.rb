# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::TelegramClient do
  subject(:client) { described_class.new(token) }

  let(:token) { "123456:AAH-secret_token" }
  let(:api) { "https://api.telegram.org/bot#{token}" }

  def ok(result)
    { status: 200, body: { ok: true, result: }.to_json, headers: { "Content-Type" => "application/json" } }
  end

  it "requires a token" do
    expect { described_class.new(nil) }.to raise_error(ArgumentError)
  end

  it "calls getMe" do
    stub_request(:post, "#{api}/getMe").to_return(ok({ id: 1, username: "city_bot" }))

    expect(client.get_me).to eq("id" => 1, "username" => "city_bot")
  end

  it "calls setWebhook with url and secret_token" do
    stub = stub_request(:post, "#{api}/setWebhook")
           .with(body: { url: "https://example.org/telegram/webhooks/1", secret_token: "abc_123", allowed_updates: ["message"], drop_pending_updates: false }.to_json,
                 headers: { "Content-Type" => "application/json" })
           .to_return(ok(true))

    expect(client.set_webhook(url: "https://example.org/telegram/webhooks/1", secret_token: "abc_123", allowed_updates: ["message"])).to be(true)
    expect(stub).to have_been_requested
  end

  it "calls deleteWebhook" do
    stub = stub_request(:post, "#{api}/deleteWebhook").with(body: { drop_pending_updates: true }.to_json).to_return(ok(true))

    client.delete_webhook(drop_pending_updates: true)

    expect(stub).to have_been_requested
  end

  it "calls sendMessage with extra options" do
    stub = stub_request(:post, "#{api}/sendMessage")
           .with(body: { chat_id: 42, text: "<b>Hi</b>", parse_mode: "HTML" }.to_json)
           .to_return(ok({ message_id: 7 }))

    expect(client.send_message(chat_id: 42, text: "<b>Hi</b>", parse_mode: "HTML")).to eq("message_id" => 7)
    expect(stub).to have_been_requested
  end

  it "calls answerCallbackQuery" do
    stub = stub_request(:post, "#{api}/answerCallbackQuery")
           .with(body: { callback_query_id: "cb1", text: "OK" }.to_json)
           .to_return(ok(true))

    client.answer_callback_query(callback_query_id: "cb1", text: "OK")

    expect(stub).to have_been_requested
  end

  it "raises RateLimitedError with retry_after on 429" do
    stub_request(:post, "#{api}/sendMessage").to_return(
      status: 429,
      body: { ok: false, error_code: 429, description: "Too Many Requests: retry after 17", parameters: { retry_after: 17 } }.to_json
    )

    expect { client.send_message(chat_id: 1, text: "x") }.to raise_error(described_class::RateLimitedError) { |error|
      expect(error.retry_after).to eq(17)
      expect(error.error_code).to eq(429)
      expect(error).to be_a(described_class::Error)
    }
  end

  it "raises ApiError on ok: false without leaking the token" do
    stub_request(:post, "#{api}/getMe").to_return(status: 401, body: { ok: false, error_code: 401, description: "Unauthorized" }.to_json)

    expect { client.get_me }.to raise_error(described_class::ApiError) { |error|
      expect(error.error_code).to eq(401)
      expect(error.description).to eq("Unauthorized")
      expect(error.message).not_to include(token)
    }
  end

  it "raises NetworkError on timeouts" do
    stub_request(:post, "#{api}/getMe").to_timeout

    expect { client.get_me }.to raise_error(described_class::NetworkError) { |error| expect(error.message).not_to include(token) }
  end

  it "raises NetworkError on a non JSON answer" do
    stub_request(:post, "#{api}/getMe").to_return(status: 502, body: "<html>Bad gateway</html>")

    expect { client.get_me }.to raise_error(described_class::NetworkError)
  end
end
