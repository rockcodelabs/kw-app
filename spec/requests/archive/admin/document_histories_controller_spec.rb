# frozen_string_literal: true

require 'rails_helper'

# The history page of a document (who changed what and when), read from the PaperTrail versions.
RSpec.describe 'Archive::Admin::DocumentHistories', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office'], first_name: 'Anna', last_name: 'Nowak') }
  let(:manager) { create(:user, :with_membership, roles: ['office_king']) }
  let(:document) { create(:archive_document, title: 'Umowa') }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  def edit_as(user, &block)
    PaperTrail.request(whodunnit: user.id.to_s, enabled: true, &block)
  end

  it 'is routed in Polish' do
    expect(archive_document_history_path(document)).to eq("/archiwum/dokumenty/#{document.id}/historia")
  end

  context 'when signed in as the office' do
    before { sign_in(office) }

    it 'shows who changed what, newest first' do
      edit_as(office) { document.update!(title: 'Umowa o dzieło', author: 'Jan Nowak') }

      get archive_document_history_path(document)

      expect(response).to have_http_status(:ok)
      entries = page_html.css('.archive-history__entry')
      expect(entries.size).to eq(2)
      expect(entries.first.text).to include('Zmieniono dane', 'Anna Nowak', 'Tytuł', 'Umowa', 'Umowa o dzieło', 'Autor', 'Jan Nowak')
      expect(entries.last.text).to include('Dodano dokument')
    end

    it 'shows the trash and the restore, with who did it' do
      edit_as(manager) { document.update!(deleted_at: Time.current) }
      edit_as(manager) { document.update!(deleted_at: nil) }

      get archive_document_history_path(document)

      texts = page_html.css('.archive-history__entry').map(&:text)
      expect(texts.first).to include('Przywrócono z kosza', manager.display_name)
      expect(texts.second).to include('Przeniesiono do kosza', manager.display_name)
    end

    it 'escapes what was typed' do
      edit_as(office) { document.update!(title: '<script>alert(1)</script>') }

      get archive_document_history_path(document)

      expect(response.body).not_to include('<script>alert(1)</script>')
      expect(response.body).to include('&lt;script&gt;')
    end

    it 'has a way back to the document and is never cached' do
      get archive_document_history_path(document)

      expect(page_html.at_css("a[href='#{archive_document_path(document)}']")).to be_present
      expect(response.headers['Cache-Control']).to include('no-store')
    end

    it 'does not show the history of a document in the trash' do
      document.update!(deleted_at: Time.current)

      get archive_document_history_path(document)

      expect(response).to have_http_status(:found)
      expect(response.body).not_to include('Dodano dokument')
    end
  end

  %w[office_king admin].each do |role|
    it "shows #{role} the history of a document in the trash" do
      document.update!(deleted_at: Time.current)
      sign_in_with([role])

      get archive_document_history_path(document)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Dodano dokument')
    end
  end

  [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
   %w[secondary_management]].each do |roles|
    it "refuses #{roles.empty? ? 'a plain member' : roles.first}" do
      sign_in_with(roles)

      get archive_document_history_path(document)

      expect(response).to have_http_status(:found)
      expect(response.body).not_to include('Dodano dokument')
    end
  end

  it 'sends a visitor who is not signed in to the sign-in page' do
    get archive_document_history_path(document)

    expect(response.location).to include('/users/sign_in')
  end

  it 'redirects for a document that does not exist' do
    sign_in(office)

    get archive_document_history_path(document_id: 0)

    expect(response).to have_http_status(:found)
  end
end
