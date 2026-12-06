# frozen_string_literal: true

require "decidim/core/test/factories"

FactoryBot.define do
  factory :telegram_bot, class: "Decidim::Telegram::Bot" do
    organization
    sequence(:username) { |n| "decidim_test_#{n}_bot" }
    sequence(:token) { |n| "#{100_000 + n}:AAH-test_token_#{n}" }
    webhook_secret { Decidim::Telegram::Bot.generate_webhook_secret }
    status { "active" }
    webhook_registered_at { Time.current }

    trait :draft do
      status { "draft" }
      webhook_secret { nil }
      webhook_registered_at { nil }
    end

    trait :paused do
      status { "paused" }
    end
  end

  factory :telegram_inbound_update, class: "Decidim::Telegram::InboundUpdate" do
    bot factory: :telegram_bot
    sequence(:update_id) { |n| 900_000_000 + n }
    payload { { "update_id" => update_id, "message" => { "message_id" => 1, "text" => "hi" } } }
  end

  factory :telegram_account, class: "Decidim::Telegram::Account" do
    bot factory: :telegram_bot
    user { association :user, :confirmed, organization: bot.organization }
    sequence(:telegram_user_id) { |n| 200_000_000 + n }
    sequence(:username) { |n| "telegram_user_#{n}" }
  end

  factory :telegram_chat_link, class: "Decidim::Telegram::ChatLink" do
    bot factory: :telegram_bot
    participatory_space { association :participatory_process, organization: bot.organization }
    sequence(:chat_id) { |n| -1_009_000_100_000 - n }
    sequence(:chat_title) { |n| "Telegram group #{n}" }
    active { true }

    trait :inactive do
      active { false }
    end
  end
end
