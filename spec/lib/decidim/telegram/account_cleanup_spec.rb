# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::AccountCleanup do
  let(:organization) { create(:organization) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:user) { create(:user, :confirmed, organization:) }
  let(:other_user) { create(:user, :confirmed, organization:) }
  let(:space) { create(:participatory_process, organization:) }
  let(:form) { Decidim::DeleteAccountForm.from_params(delete_reason: "LGPD").with_context(current_user: user) }

  let!(:account) { create(:telegram_account, bot:, user:, username: "maria_teste") }
  let!(:other_account) { create(:telegram_account, bot:, user: other_user) }

  before do
    Decidim::Telegram::LinkToken.generate!(user:, bot:)
    Decidim::Telegram::LinkToken.generate!(user: other_user, bot:)
    Decidim::Telegram::GroupLinkToken.generate!(user:, bot:, participatory_space: space)
  end

  it "deletes the Telegram account and the tokens of a user who deletes their Decidim account" do
    expect { Decidim::DestroyAccount.call(form) }.to broadcast(:ok)

    expect(user.reload).to be_deleted
    expect(Decidim::Telegram::Account.where(id: account.id)).to be_empty
    expect(Decidim::Telegram::LinkToken.where(decidim_user_id: user.id)).to be_empty
    expect(Decidim::Telegram::GroupLinkToken.where(decidim_user_id: user.id)).to be_empty
  end

  it "keeps the data of other users" do
    Decidim::DestroyAccount.call(form)

    expect(other_account.reload).to be_present
    expect(Decidim::Telegram::LinkToken.where(decidim_user_id: other_user.id).count).to eq(1)
  end
end
