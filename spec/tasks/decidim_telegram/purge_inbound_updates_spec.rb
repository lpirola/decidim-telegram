# frozen_string_literal: true

require "spec_helper"

describe "rake decidim_telegram:purge_inbound_updates", type: :task do
  let!(:old_update) { create(:telegram_inbound_update, created_at: 31.days.ago) }
  let!(:new_update) { create(:telegram_inbound_update) }

  after { task.reenable }

  it "purges the updates older than the retention" do
    task.invoke

    expect(Decidim::Telegram::InboundUpdate.pluck(:id)).to contain_exactly(new_update.id)
  end
end
