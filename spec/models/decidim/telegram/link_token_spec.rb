# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::LinkToken do
  let(:bot) { create(:telegram_bot) }
  let(:user) { create(:user, :confirmed, organization: bot.organization) }

  describe ".generate!" do
    it "stores only the digest of a 32-char URL-safe token that expires in 15 minutes" do
      record, raw_token = described_class.generate!(user:, bot:)

      expect(raw_token).to match(/\A[A-Za-z0-9_-]{32}\z/)
      expect(record.token_digest).to eq(Digest::SHA256.hexdigest(raw_token))
      expect(record.attributes.values).not_to include(raw_token)
      expect(record.expires_at).to be_within(5.seconds).of(15.minutes.from_now)
      expect(bot.start_deep_link(raw_token).length).to be < 100
    end

    it "refuses a user of another organization" do
      expect { described_class.generate!(user: create(:user), bot:) }.to raise_error(ArgumentError)
    end
  end

  describe "#consume!" do
    let(:raw_token) { described_class.generate!(user:, bot:).last }
    let(:token) { described_class.lookup(raw_token) }

    it "succeeds once" do
      expect(token.consume!).to be(true)
      expect(described_class.lookup(raw_token).consume!).to be(false)
    end

    it "fails for a stale copy already consumed elsewhere" do
      stale = described_class.lookup(raw_token)
      expect(token.consume!).to be(true)

      expect(stale.consumed_at).to be_nil
      expect(stale.consume!).to be(false)
    end

    it "fails after expiring" do
      token
      travel_to(16.minutes.from_now) { expect(token.consume!).to be(false) }
    end
  end

  it "does not find malformed tokens" do
    expect(described_class.lookup("short")).to be_nil
    expect(described_class.lookup(nil)).to be_nil
  end
end
