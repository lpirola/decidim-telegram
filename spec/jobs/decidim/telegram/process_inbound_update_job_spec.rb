# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::ProcessInboundUpdateJob do
  let(:inbound_update) { create(:telegram_inbound_update) }
  let(:router) { instance_double(Decidim::Telegram::UpdateRouter, call: nil) }

  before { allow(Decidim::Telegram::UpdateRouter).to receive(:new).and_return(router) }

  it "routes the update and marks it processed" do
    described_class.perform_now(inbound_update.id)

    expect(router).to have_received(:call).once
    expect(inbound_update.reload.processed_at).to be_present
  end

  it "keeps only the update_id of the payload once processed (LGPD minimization)" do
    inbound_update.update!(payload: { "update_id" => inbound_update.update_id, "message" => { "from" => { "first_name" => "Maria" }, "text" => "hello" } })

    described_class.perform_now(inbound_update.id)

    expect(inbound_update.reload.payload).to eq("update_id" => inbound_update.update_id)
  end

  it "keeps the whole payload of an update left unprocessed (the bot is paused)" do
    payload = { "update_id" => inbound_update.update_id, "message" => { "text" => "hello" } }
    inbound_update.update!(payload:)
    inbound_update.bot.update!(status: "paused")

    described_class.perform_now(inbound_update.id)

    expect(inbound_update.reload.payload).to eq(payload)
  end

  it "does not route an update twice" do
    2.times { described_class.perform_now(inbound_update.id) }

    expect(router).to have_received(:call).once
  end

  it "leaves the update unprocessed while the bot is paused" do
    inbound_update.bot.update!(status: "paused")

    described_class.perform_now(inbound_update.id)

    expect(router).not_to have_received(:call)
    expect(inbound_update.reload.processed_at).to be_nil
  end

  it "ignores a purged update" do
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
