# frozen_string_literal: true

require "spec_helper"

# The plan names this file after the feature (debates), not the job class.
describe Decidim::Telegram::NotifyGroupsJob do # rubocop:disable RSpec/SpecFilePathFormat
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, available_locales: [:en], default_locale: :en) }
  let(:admin) { create(:user, :admin, :confirmed, organization:) }
  let(:participant) { create(:user, :confirmed, organization:) }
  let(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, :with_steps, organization:) }
  let(:component) { create(:debates_component, participatory_space: space) }
  let!(:group) { create(:telegram_chat_link, bot:, participatory_space: space) }
  let!(:other_group) { create(:telegram_chat_link, bot:, participatory_space: space) }
  let(:url) { "https://api.telegram.org/bot#{bot.token}/sendMessage" }
  let(:participant_form) do
    double(
      invalid?: false,
      title: "Should we <b>plant</b> trees?",
      description: "Description",
      taxonomizations: [],
      current_user: participant,
      current_component: component,
      current_organization: organization,
      add_attachments: [],
      attachments: [],
      errors: ActiveModel::Errors.new(self)
    )
  end
  let(:admin_form) do
    double(
      invalid?: false,
      title: { en: "Official debate" },
      description: { en: "Description" },
      information_updates: { en: "" },
      instructions: { en: "Instructions" },
      start_time: nil,
      end_time: nil,
      taxonomizations: [],
      current_user: admin,
      current_component: component,
      component:,
      current_organization: organization,
      finite: false,
      comments_enabled: true,
      comments_layout: "single_column",
      add_attachments: [],
      attachments: [],
      errors: ActiveModel::Errors.new(self)
    )
  end

  before do
    stub_request(:post, url).to_return(status: 200, body: { ok: true, result: { message_id: 55 } }.to_json)
  end

  def sends_to(chat_link, text)
    a_request(:post, url).with(body: hash_including(
      "chat_id" => chat_link.chat_id,
      "parse_mode" => "HTML",
      "text" => a_string_including("<b>New debate</b>", text),
      "reply_markup" => { "inline_keyboard" => [[{ "text" => "View on the platform", "url" => Decidim::ResourceLocatorPresenter.new(Decidim::Debates::Debate.last).url }]] }
    ))
  end

  def run
    perform_enqueued_jobs(only: described_class) do
      expect { yield }.to broadcast(:ok)
    end
  end

  it "sends one message per group for a participant CreateDebate" do
    run { Decidim::Debates::CreateDebate.call(participant_form) }

    expect(sends_to(group, "<b>Should we &lt;b&gt;plant&lt;/b&gt; trees?</b>")).to have_been_made.once
    expect(sends_to(other_group, "<b>Should we &lt;b&gt;plant&lt;/b&gt; trees?</b>")).to have_been_made.once
    expect(a_request(:post, url)).to have_been_made.twice
  end

  it "sends one message per group for an admin CreateDebate" do
    run { Decidim::Debates::Admin::CreateDebate.call(admin_form) }

    expect(sends_to(group, "<b>Official debate</b>")).to have_been_made.once
    expect(sends_to(other_group, "<b>Official debate</b>")).to have_been_made.once
    expect(a_request(:post, url)).to have_been_made.twice
  end

  it "records the outbound messages" do
    run { Decidim::Debates::Admin::CreateDebate.call(admin_form) }

    debate = Decidim::Debates::Debate.last
    expect(Decidim::Telegram::OutboundMessage.order(:id).pluck(:chat_id, :message_id, :resource_gid)).to eq(
      [[group.chat_id, 55, debate.to_global_id.to_s], [other_group.chat_id, 55, debate.to_global_id.to_s]]
    )
  end

  context "when the space is private" do
    let(:space) { create(:participatory_process, :with_steps, :restricted, organization:) }

    it "sends nothing" do
      run { Decidim::Debates::CreateDebate.call(participant_form) }
      run { Decidim::Debates::Admin::CreateDebate.call(admin_form) }

      expect(a_request(:post, url)).not_to have_been_made
    end
  end

  context "when the component is not published" do
    let(:component) { create(:debates_component, :unpublished, participatory_space: space) }

    it "sends nothing" do
      run { Decidim::Debates::Admin::CreateDebate.call(admin_form) }

      expect(a_request(:post, url)).not_to have_been_made
    end
  end

  it "does not send a hidden debate" do
    debate = create(:debate, component:)
    create(:moderation, :hidden, reportable: debate)

    described_class.perform_now(debate.to_global_id.to_s)

    expect(a_request(:post, url)).not_to have_been_made
  end

  it "skips groups with debate notifications off and inactive groups" do
    group.update!(notify_debates: false)
    other_group.update!(active: false)

    expect { Decidim::Debates::CreateDebate.call(participant_form) }.not_to have_enqueued_job(described_class)
    described_class.perform_now(Decidim::Debates::Debate.last.to_global_id.to_s)

    expect(a_request(:post, url)).not_to have_been_made
  end

  it "does not post a debate to a group with only meeting notifications" do
    group.update!(notify_meetings: true, notify_debates: false)

    run { Decidim::Debates::Admin::CreateDebate.call(admin_form) }

    expect(a_request(:post, url).with(body: hash_including("chat_id" => group.chat_id))).not_to have_been_made
    expect(a_request(:post, url)).to have_been_made.once
  end
end
