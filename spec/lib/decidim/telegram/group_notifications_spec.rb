# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::GroupNotifications do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, :with_steps, organization:) }
  let(:component) { create(:debates_component, participatory_space: space) }
  let!(:debate) { create(:debate, component:) }
  let(:data) { { resource: debate, extra: { type: "participatory_space" } } }

  before { create(:telegram_chat_link, bot:, participatory_space: space) }

  # Decidim 0.32.1 (the deployed version) does not set this on
  # `Decidim::ApplicationJob`; 0.32.2+ does. Run as 0.32.1.
  around do |example|
    original = Decidim::ApplicationJob.enqueue_after_transaction_commit
    Decidim::ApplicationJob.enqueue_after_transaction_commit = false
    example.run
  ensure
    Decidim::ApplicationJob.enqueue_after_transaction_commit = original
  end

  def enqueued_notifications
    enqueued_jobs.count { |job| job[:job] == Decidim::Telegram::NotifyGroupsJob }
  end

  # Core commands publish the event inside their transaction. With an
  # in-process adapter (Async) a job enqueued there can run before the
  # commit, find no record and post nothing.
  it "does not enqueue the job while the publishing transaction is still open" do
    inside = nil

    ActiveRecord::Base.transaction(requires_new: true) do
      described_class.enqueue(data, :debates)
      inside = enqueued_notifications
    end

    expect(inside).to eq(0)
    expect(Decidim::Telegram::NotifyGroupsJob).to have_been_enqueued.with(debate.to_global_id.to_s).once
  end

  it "enqueues nothing when the publishing transaction rolls back" do
    ActiveRecord::Base.transaction(requires_new: true) do
      described_class.enqueue(data, :debates)
      raise ActiveRecord::Rollback
    end

    expect(enqueued_notifications).to eq(0)
  end

  it "enqueues right away outside a transaction" do
    described_class.enqueue(data, :debates)

    expect(Decidim::Telegram::NotifyGroupsJob).to have_been_enqueued.with(debate.to_global_id.to_s).once
  end

  it "defers every job of the gem until commit" do
    root = Decidim::Telegram::Engine.root
    jobs = Dir[root.join("app/jobs/decidim/telegram/*_job.rb")].map do |path|
      "Decidim::Telegram::#{File.basename(path, ".rb").camelize}".constantize
    end

    expect(jobs).to include(Decidim::Telegram::NotifyGroupsJob, Decidim::Telegram::SendMessageJob)
    expect(jobs.reject(&:enqueue_after_transaction_commit)).to be_empty
  end
end
