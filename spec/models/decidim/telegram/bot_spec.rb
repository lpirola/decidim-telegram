# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::Bot do
  let(:bot) { create(:telegram_bot, token: "123:AAsecret", webhook_secret: "the_secret") }

  it "stores token and webhook secret encrypted" do
    raw = described_class.connection.select_one("SELECT token, webhook_secret FROM decidim_telegram_bots WHERE id = #{bot.id}")

    expect(raw["token"]).not_to include("123:AAsecret")
    expect(raw["webhook_secret"]).not_to include("the_secret")
    expect(described_class.find(bot.id).token).to eq("123:AAsecret")
    expect(described_class.find(bot.id).webhook_secret).to eq("the_secret")
  end

  it "compares the webhook secret" do
    expect(bot.valid_webhook_secret?("the_secret")).to be(true)
    expect(bot.valid_webhook_secret?("other")).to be(false)
    expect(bot.valid_webhook_secret?(nil)).to be(false)
  end

  it "allows one bot per organization" do
    expect(build(:telegram_bot, organization: bot.organization)).not_to be_valid
  end

  it "filters credentials from logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("token" => "x", "webhook_secret" => "y", "secret_token" => "z").values).to all(eq("[FILTERED]"))
    expect(bot.inspect).not_to include("123:AAsecret")
  end
end
