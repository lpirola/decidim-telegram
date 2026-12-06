# frozen_string_literal: true

require "spec_helper"

describe "Space admin manages the Telegram groups of a space" do
  let(:organization) { create(:organization) }
  let!(:bot) { create(:telegram_bot, organization:) }
  let(:space) { create(:participatory_process, organization:) }
  let(:space_type) { "participatory_processes" }
  let(:headers) { { "HOST" => organization.host } }
  let(:base) { "/#{I18n.locale}/admin/telegram/spaces/#{space_type}/#{space.slug}/chat_links" }
  let(:user) { create(:user, :admin, :confirmed, organization:) }

  before { login_as user, scope: :user }

  def extract_raw_token(body)
    body[%r{https://t\.me/#{bot.username}\?startgroup=([A-Za-z0-9_-]+)}, 1]
  end

  shared_examples "generates the group link" do
    it "renders the page and generates a single-use startgroup link bound to the space and the admin" do
      get(base, headers:)
      expect(response).to have_http_status(:ok)

      expect do
        post("#{base}/generate_link", headers:)
      end.to change(Decidim::Telegram::GroupLinkToken, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to include("no-store")
      raw_token = extract_raw_token(response.body)
      expect(raw_token).to be_present
      expect(raw_token.length).to be <= 64

      record = Decidim::Telegram::GroupLinkToken.last
      expect(record).to have_attributes(bot:, participatory_space: space, user:, consumed_at: nil)
      expect(record.token_digest).to eq(Digest::SHA256.hexdigest(raw_token))
      expect(record.token_digest).not_to include(raw_token)
      expect(record.expires_at).to be_within(1.minute).of(15.minutes.from_now)
    end
  end

  shared_examples "denied" do
    it "cannot see, generate, update nor unlink" do
      link = create(:telegram_chat_link, bot:, participatory_space: space)

      get(base, headers:)
      expect(response).to have_http_status(:found)
      expect(response.body).not_to include(link.chat_title)

      expect do
        post("#{base}/generate_link", headers:)
      end.not_to change(Decidim::Telegram::GroupLinkToken, :count)
      expect(response).to have_http_status(:found)
      expect(response.body).not_to include("startgroup=")

      patch("#{base}/#{link.id}", params: { chat_link: { notify_meetings: "false" } }, headers:)
      expect(link.reload.notify_meetings).to be(true)

      expect do
        delete("#{base}/#{link.id}", headers:)
      end.not_to change(Decidim::Telegram::ChatLink, :count)
    end
  end

  describe "access" do
    context "with an organization admin" do
      it_behaves_like "generates the group link"
    end

    context "with an admin of this process" do
      let(:user) { create(:process_admin, :confirmed, participatory_process: space) }

      it_behaves_like "generates the group link"
    end

    context "with an admin of this assembly" do
      let(:space) { create(:assembly, organization:) }
      let(:space_type) { "assemblies" }
      let(:user) { create(:assembly_admin, :confirmed, assembly: space) }

      it_behaves_like "generates the group link"
    end

    context "with an admin of another process" do
      let(:user) { create(:process_admin, :confirmed, participatory_process: create(:participatory_process, organization:)) }

      it_behaves_like "denied"
    end

    context "with an admin of another assembly" do
      let(:space) { create(:assembly, organization:) }
      let(:space_type) { "assemblies" }
      let(:user) { create(:assembly_admin, :confirmed, assembly: create(:assembly, organization:)) }

      it_behaves_like "denied"
    end

    context "with a collaborator of this process" do
      let(:user) { create(:process_collaborator, :confirmed, participatory_process: space) }

      it_behaves_like "denied"
    end

    context "with a participant" do
      let(:user) { create(:user, :confirmed, organization:) }

      it_behaves_like "denied"
    end

    context "with an admin of another organization" do
      let(:user) { create(:user, :admin, :confirmed, organization: create(:organization)) }

      it_behaves_like "denied"
    end

    context "when signed out" do
      before { logout(:user) }

      it_behaves_like "denied"
    end

    context "with a space of another organization" do
      let(:space) { create(:participatory_process, organization: create(:organization)) }

      it "returns 404 and generates nothing" do
        get(base, headers:)
        expect(response).to have_http_status(:not_found)

        expect do
          post("#{base}/generate_link", headers:)
        end.not_to change(Decidim::Telegram::GroupLinkToken, :count)
        expect(response).to have_http_status(:not_found)
      end
    end

    context "with an unknown space type" do
      it "does not route" do
        get("/#{I18n.locale}/admin/telegram/spaces/initiatives/#{space.slug}/chat_links", headers:)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "listing" do
    it "shows only the groups of this space, escaping their titles" do
      create(:telegram_chat_link, bot:, participatory_space: space, chat_title: "<script>alert(1)</script>")
      other = create(:telegram_chat_link, bot:, participatory_space: create(:participatory_process, organization:), chat_title: "Other space group")

      get(base, headers:)

      expect(response.body).not_to include("<script>alert(1)</script>")
      expect(response.body).to include("&lt;script&gt;alert(1)&lt;/script&gt;")
      expect(response.body).not_to include(other.chat_title)
    end

    it "shows the menu entry in the space admin" do
      get("/#{I18n.locale}/admin/participatory_processes/#{space.slug}/edit", headers:)

      expect(response.body).to include(base)
    end
  end

  describe "generating the link" do
    it "replaces the previous unused link of the admin" do
      post("#{base}/generate_link", headers:)
      first_token = extract_raw_token(response.body)
      post("#{base}/generate_link", headers:)

      expect(Decidim::Telegram::GroupLinkToken.where(consumed_at: nil).count).to eq(1)
      expect(Decidim::Telegram::GroupLinkToken.lookup(first_token)).to be_nil
    end

    it "is refused while the bot is not active" do
      bot.update!(status: "paused")

      expect do
        post("#{base}/generate_link", headers:)
      end.not_to change(Decidim::Telegram::GroupLinkToken, :count)
      expect(response).to redirect_to(base)
    end
  end

  describe "switching notifications and unlinking" do
    let!(:link) { create(:telegram_chat_link, bot:, participatory_space: space) }

    it "turns meetings and debates notifications off and on" do
      patch("#{base}/#{link.id}", params: { chat_link: { notify_meetings: "false" } }, headers:)
      expect(response).to redirect_to(base)
      expect(link.reload).to have_attributes(notify_meetings: false, notify_debates: true)

      patch("#{base}/#{link.id}", params: { chat_link: { notify_debates: "false" } }, headers:)
      expect(link.reload).to have_attributes(notify_meetings: false, notify_debates: false)

      patch("#{base}/#{link.id}", params: { chat_link: { notify_meetings: "true", active: "false", chat_id: "1" } }, headers:)
      expect(link.reload).to have_attributes(notify_meetings: true, active: true)
      expect(link.chat_id).not_to eq(1)
    end

    it "asks for confirmation before unlinking (Decidim's data-confirm)" do
      get(base, headers:)

      expect(response.body).to match(/<button[^>]*data-confirm="[^"]+"[^>]*>\s*Unlink/)
      expect(response.body).not_to include("data-turbo-confirm")
    end

    it "unlinks the group" do
      expect do
        delete("#{base}/#{link.id}", headers:)
      end.to change(Decidim::Telegram::ChatLink, :count).by(-1)
      expect(response).to redirect_to(base)
    end

    it "returns 404 when updating a link of another space and does not touch it" do
      other_link = create(:telegram_chat_link, bot:, participatory_space: create(:participatory_process, organization:))

      patch("#{base}/#{other_link.id}", params: { chat_link: { notify_meetings: "false" } }, headers:)
      expect(response).to have_http_status(:not_found)
      expect(other_link.reload.notify_meetings).to be(true)
    end

    it "returns 404 when unlinking a link of another space and keeps it" do
      other_link = create(:telegram_chat_link, bot:, participatory_space: create(:participatory_process, organization:))

      delete("#{base}/#{other_link.id}", headers:)
      expect(response).to have_http_status(:not_found)
      expect(other_link.reload).to be_persisted
    end

    it "returns 404 for a link of another organization" do
      other_link = create(:telegram_chat_link)

      delete("#{base}/#{other_link.id}", headers:)

      expect(response).to have_http_status(:not_found)
      expect(Decidim::Telegram::ChatLink.exists?(other_link.id)).to be(true)
    end
  end
end
