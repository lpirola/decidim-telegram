# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::Account do
  subject(:account) { create(:telegram_account) }

  it { is_expected.to be_valid }
  it { is_expected.to be_actionable }

  it "is unique per bot and Telegram user" do
    duplicate = build(:telegram_account, bot: account.bot, telegram_user_id: account.telegram_user_id)

    expect(duplicate).not_to be_valid
    expect { duplicate.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "is unique per bot and Decidim user" do
    duplicate = build(:telegram_account, bot: account.bot, user: account.user)

    expect(duplicate).not_to be_valid
    expect { duplicate.save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "allows the same Telegram user at another organization's bot" do
    expect(build(:telegram_account, telegram_user_id: account.telegram_user_id)).to be_valid
  end

  it "requires the user to belong to the bot organization" do
    expect(build(:telegram_account, bot: account.bot, user: create(:user, :confirmed))).not_to be_valid
  end

  it "strips the @ from the username" do
    account.update!(username: "@maria")

    expect(account.username).to eq("maria")
    expect(account.display_username).to eq("@maria")
  end

  describe "#actionable?" do
    it "is false for a blocked user" do
      account.user.update!(blocked: true, blocked_at: Time.current)

      expect(account).not_to be_actionable
    end

    it "is false for a deleted user" do
      account.user.update!(deleted_at: Time.current)

      expect(account).not_to be_actionable
    end

    it "is false for a user without the current terms of service" do
      account.user.update!(accepted_tos_version: nil)

      expect(account).not_to be_actionable
    end

    it "is false for an unconfirmed user" do
      account.user.update!(confirmed_at: nil)

      expect(account).not_to be_actionable
    end
  end
end
