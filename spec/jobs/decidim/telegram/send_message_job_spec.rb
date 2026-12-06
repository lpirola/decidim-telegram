# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::SendMessageJob do
  let(:bot) { create(:telegram_bot) }
  let(:url) { "https://api.telegram.org/bot#{bot.token}/sendMessage" }

  it "sends the message" do
    request = stub_request(:post, url)
              .with(body: { chat_id: 42, text: "Hi" }.to_json)
              .to_return(status: 200, body: { ok: true, result: { message_id: 1 } }.to_json)

    described_class.perform_now(bot.id, 42, "Hi")

    expect(request).to have_been_made.once
  end

  it "retries after the retry_after Telegram asks for on 429" do
    stub_request(:post, url)
      .to_return(status: 429, body: { ok: false, error_code: 429, description: "Too Many Requests: retry after 7", parameters: { retry_after: 7 } }.to_json)

    freeze_time do
      expect { described_class.perform_now(bot.id, 42, "Hi") }
        .to have_enqueued_job(described_class).with(bot.id, 42, "Hi").at(7.seconds.from_now)
    end
  end

  it "gives up after the maximum attempts" do
    stub_request(:post, url)
      .to_return(status: 429, body: { ok: false, error_code: 429, description: "Too Many Requests", parameters: { retry_after: 1 } }.to_json)

    job = described_class.new(bot.id, 42, "Hi")
    job.executions = described_class::MAX_ATTEMPTS - 1

    expect { job.perform_now }.not_to have_enqueued_job(described_class)
  end

  it "does not send when the bot is paused" do
    bot.update!(status: "paused")
    request = stub_request(:post, url)

    described_class.perform_now(bot.id, 42, "Hi")

    expect(request).not_to have_been_requested
  end
end
