# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::UpdateRouter do
  subject(:router) { described_class.new(inbound_update) }

  let(:payload) { JSON.parse(Rails.root.join("../fixtures/updates/private_message.json").read) }
  let(:inbound_update) { create(:telegram_inbound_update, payload:, update_id: payload["update_id"]) }

  it "ignores the update when no handler is registered" do
    described_class.handlers.clear

    expect(router.call).to be_nil
  end

  it "builds the context of the update" do
    expect(router.context.update_type).to eq("message")
    expect(router.context.text).to eq("Olá")
    expect(router.context).to be_private_chat
    expect(router.context.from["id"]).to eq(100_000_001)
    expect(router.context.bot).to eq(inbound_update.bot)
  end

  it "dispatches to the first registered handler that handles the update" do
    skipped = Class.new do
      def self.handles?(_context) = false
    end
    handler = Class.new do
      def self.handles?(context) = context.update_type == "message"

      def initialize(context)
        @context = context
      end

      def call = "handled #{@context.text}"
    end

    described_class.register(:skipped, skipped)
    described_class.register(:message, handler)

    expect(router.call).to eq("handled Olá")
  end
end
