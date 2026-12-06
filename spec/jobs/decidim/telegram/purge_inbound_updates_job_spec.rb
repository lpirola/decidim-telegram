# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::PurgeInboundUpdatesJob do
  let(:bot) { create(:telegram_bot) }
  let!(:old_processed) { create(:telegram_inbound_update, bot:, processed_at: 40.days.ago, created_at: 40.days.ago) }
  let!(:old_unprocessed) { create(:telegram_inbound_update, bot:, created_at: 31.days.ago) }
  let!(:recent) { create(:telegram_inbound_update, bot:, created_at: 29.days.ago) }
  let!(:fresh) { create(:telegram_inbound_update, bot:) }

  it "deletes only updates older than the default 30 days" do
    expect(Decidim::Telegram.inbound_updates_retention_days).to eq(30)

    described_class.perform_now

    expect(Decidim::Telegram::InboundUpdate.pluck(:id)).to contain_exactly(recent.id, fresh.id)
  end

  it "accepts a custom number of days" do
    described_class.perform_now(35)

    expect(Decidim::Telegram::InboundUpdate.pluck(:id)).to contain_exactly(old_unprocessed.id, recent.id, fresh.id)
  end

  it "uses the configured retention" do
    allow(Decidim::Telegram).to receive(:inbound_updates_retention_days).and_return(10)

    described_class.perform_now

    expect(Decidim::Telegram::InboundUpdate.pluck(:id)).to contain_exactly(fresh.id)
  end

  it "deletes the expired and consumed link tokens and keeps the usable ones" do
    user = create(:user, :confirmed, organization: bot.organization)
    space = create(:participatory_process, organization: bot.organization)
    expired = Decidim::Telegram::LinkToken.generate!(user:, bot:).first
    expired.update!(expires_at: 1.minute.ago)
    consumed = Decidim::Telegram::GroupLinkToken.generate!(user:, bot:, participatory_space: space).first
    consumed.consume!
    usable = Decidim::Telegram::LinkToken.generate!(user: create(:user, :confirmed, organization: bot.organization), bot:).first
    usable_group = Decidim::Telegram::GroupLinkToken.generate!(user:, bot:, participatory_space: create(:participatory_process, organization: bot.organization)).first

    travel_to(Decidim::Telegram::LinkToken::TTL.from_now - 1.minute) { described_class.perform_now }
    expect(Decidim::Telegram::LinkToken.pluck(:id)).to contain_exactly(usable.id)
    expect(Decidim::Telegram::GroupLinkToken.pluck(:id)).to contain_exactly(consumed.id, usable_group.id)

    travel_to(Decidim::Telegram::LinkToken::TTL.from_now + 1.second) { described_class.perform_now }
    expect(Decidim::Telegram::LinkToken.count).to eq(0)
    expect(Decidim::Telegram::GroupLinkToken.count).to eq(0)
  end

  # N14: safety net for `AccountCleanup`, which swallows its errors.
  it "deletes the Telegram accounts and tokens of deleted users and keeps the others" do
    space = create(:participatory_process, organization: bot.organization)
    deleted = create(:user, :confirmed, organization: bot.organization)
    active = create(:user, :confirmed, organization: bot.organization)
    other_bot = create(:telegram_bot)
    other_org_user = create(:user, :confirmed, organization: other_bot.organization)
    [[deleted, bot], [active, bot], [other_org_user, other_bot]].each do |user, user_bot|
      create(:telegram_account, bot: user_bot, user:)
      Decidim::Telegram::LinkToken.generate!(user:, bot: user_bot)
    end
    Decidim::Telegram::GroupLinkToken.generate!(user: deleted, bot:, participatory_space: space)
    Decidim::Telegram::GroupLinkToken.generate!(user: active, bot:, participatory_space: space)
    deleted.update!(deleted_at: Time.current)

    described_class.perform_now

    [Decidim::Telegram::Account, Decidim::Telegram::LinkToken].each do |model|
      expect(model.pluck(:decidim_user_id)).to contain_exactly(active.id, other_org_user.id)
    end
    expect(Decidim::Telegram::GroupLinkToken.pluck(:decidim_user_id)).to contain_exactly(active.id)
  end

  it "refuses a non positive number of days" do
    expect { described_class.perform_now(0) }.to raise_error(ArgumentError)
    expect(Decidim::Telegram::InboundUpdate.count).to eq(4)
  end
end
