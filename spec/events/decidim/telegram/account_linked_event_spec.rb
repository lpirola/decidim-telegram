# frozen_string_literal: true

require "spec_helper"

describe Decidim::Telegram::AccountLinkedEvent do
  let(:organization) { create(:organization) }
  let(:user) { create(:user, :confirmed, organization:) }
  let(:extra) { {} }
  let(:event) do
    described_class.new(
      resource: user,
      event_name: "decidim.events.telegram.account_linked",
      user:,
      user_role: :affected_user,
      extra:
    )
  end

  it "tells about the link and links to the unlink page" do
    expect(event.notification_title).to include("A Telegram account was linked", "/telegram/account", "/desvincular")
    expect(event.email_subject).to eq("Telegram account linked")
    expect(event.email_intro).to include("A Telegram account was linked")
    expect(event.email_outro).to include("/telegram/account")
  end

  # B3/B4: the event renders no Telegram data, so there is no channel value
  # to escape (`.ai/security.md` §4) nor to log (§5). A notification stored
  # with the old `extra` (or a forged one) must not bring the value back,
  # raw or escaped.
  context "with Telegram data in extra" do
    let(:extra) { { telegram_username: "<script>alert(1)</script>maria_teste" } }

    it "renders none of it in the notification and the e-mail" do
      [event.notification_title, event.email_subject, event.email_intro, event.email_outro].each do |text|
        expect(text).not_to include("<script>")
        expect(text).not_to include("&lt;script&gt;")
        expect(text).not_to include("maria_teste")
      end
    end
  end
end
