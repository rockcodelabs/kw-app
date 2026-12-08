# frozen_string_literal: true

require 'rails_helper'

# The trash: moving a document there (DELETE of the document), the "Usunięte" list, restoring and removing for good.
# Only office_king and admin may do any of it (docs/DOCUMENT_ARCHIVE_PLAN.md decisions 2 and 12).
RSpec.describe 'Archive::Admin::TrashedDocuments', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:manager) { create(:user, :with_membership, roles: ['office_king']) }
  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let(:trashed) { create(:archive_document, :trashed, title: 'Stary dokument') }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  def follow_message
    follow_redirect!
    response.body
  end

  it 'is routed in Polish' do
    expect(archive_trashed_documents_path).to eq('/archiwum/usuniete')
    expect(archive_trashed_document_path(trashed)).to eq("/archiwum/usuniete/#{trashed.id}")
  end

  describe 'DELETE /archiwum/dokumenty/:id (move to the trash)' do
    %w[office_king admin].each do |role|
      it "lets #{role} move a document to the trash, keeping its pages and links" do
        page = create(:archive_page, document: document)
        sign_in_with([role])

        delete archive_document_path(document)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_documents_path)
        expect(document.reload).to be_trashed
        expect(document.pages).to eq([page])
        expect(follow_message).to include('Dokument przeniesiony do kosza')
      end
    end

    it 'records who did it in the history' do
      sign_in(manager)

      delete archive_document_path(document)

      expect(document.versions.last.whodunnit).to eq(manager.id.to_s)
    end

    it 'is harmless when done twice' do
      sign_in(manager)

      2.times { delete archive_document_path(document) }

      expect(response).to have_http_status(:see_other)
      expect(document.reload).to be_trashed
    end

    it 'does not let the office do it' do
      sign_in(office)

      delete archive_document_path(document)

      expect(response).to have_http_status(:found)
      expect(document.reload).not_to be_trashed
    end

    [[], %w[marketing], %w[library]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first}" do
        sign_in_with(roles)

        delete archive_document_path(document)

        expect(document.reload).not_to be_trashed
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      delete archive_document_path(document)

      expect(response.location).to include('/users/sign_in')
      expect(document.reload).not_to be_trashed
    end

    it 'redirects for a document that does not exist' do
      sign_in(manager)

      delete archive_document_path(id: 0)

      expect(response).to have_http_status(:found)
    end
  end

  describe 'GET /archiwum/usuniete (the list)' do
    before { sign_in(manager) }

    it 'lists only the documents in the trash, the most recently deleted first' do
      older = create(:archive_document, title: 'Starsze', deleted_at: 3.days.ago)
      newer = create(:archive_document, title: 'Nowsze', deleted_at: 1.hour.ago)
      document

      get archive_trashed_documents_path

      expect(response).to have_http_status(:ok)
      titles = page_html.css('.archive-card__title').map { |node| node.text.strip }
      expect(titles).to eq([newer.title, older.title])
      expect(response.body).not_to include('Umowa o dzieło')
    end

    it 'shows when it was deleted and offers restore and removal for good for each' do
      trashed.update_columns(deleted_at: Time.zone.local(2026, 12, 1, 14, 30))

      get archive_trashed_documents_path

      expect(response.body).to include('Usunięto: 01.12.2026')
      restore = page_html.css('form').find { |form| form['action'] == archive_trashed_document_path(trashed) && form.at_css('input[name="_method"][value="patch"]') }
      purge = page_html.css('form').find { |form| form['action'] == archive_trashed_document_path(trashed) && form.at_css('input[name="_method"][value="delete"]') }
      expect(restore).to be_present
      expect(purge['data-confirm']).to include('na stałe')
    end

    it 'says so when the trash is empty' do
      get archive_trashed_documents_path

      expect(response.body).to include('Kosz jest pusty')
    end

    it 'is private and never cached' do
      get archive_trashed_documents_path

      expect(response.headers['Cache-Control']).to include('no-store')
    end

    it 'is linked from the archive list, for managers only' do
      get archive_documents_path
      expect(page_html.at_css("a[href='#{archive_trashed_documents_path}']")).to be_present

      sign_in(office)
      get archive_documents_path
      expect(page_html.at_css("a[href='#{archive_trashed_documents_path}']")).to be_nil
    end

    it 'does not show the office the trash' do
      trashed
      sign_in(office)

      get archive_trashed_documents_path

      expect(response).to have_http_status(:found)
      expect(response.body).not_to include('Stary dokument')
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      sign_out(manager)

      get archive_trashed_documents_path

      expect(response.location).to include('/users/sign_in')
    end
  end

  describe 'PATCH /archiwum/usuniete/:id (restore)' do
    it 'brings the document back and shows it' do
      sign_in(manager)

      patch archive_trashed_document_path(trashed)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(archive_document_path(trashed))
      expect(trashed.reload).not_to be_trashed
      expect(follow_message).to include('Dokument przywrócony')
    end

    it 'records who did it in the history' do
      sign_in(manager)

      patch archive_trashed_document_path(trashed)

      expect(trashed.versions.last.whodunnit).to eq(manager.id.to_s)
    end

    it 'does not let the office do it' do
      sign_in(office)

      patch archive_trashed_document_path(trashed)

      expect(response).to have_http_status(:found)
      expect(trashed.reload).to be_trashed
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      patch archive_trashed_document_path(trashed)

      expect(response.location).to include('/users/sign_in')
      expect(trashed.reload).to be_trashed
    end
  end

  describe 'DELETE /archiwum/usuniete/:id (remove for good)' do
    it 'removes the document, its pages and its links, and goes back to the trash' do
      create(:archive_page, document: trashed)
      create(:archive_document_contract, document: trashed)
      sign_in(manager)

      expect { delete archive_trashed_document_path(trashed) }
        .to change(Archive::DocumentRecord, :count).by(-1)
        .and change(Archive::PageRecord, :count).by(-1)
        .and change(Archive::DocumentContractRecord, :count).by(-1)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(archive_trashed_documents_path)
      expect(follow_message).to include('Dokument usunięty na stałe')
    end

    it 'removes the stored files too' do
      create(:archive_page, document: trashed)
      sign_in(manager)
      expect(stored_page_files).not_to be_empty

      delete archive_trashed_document_path(trashed)

      expect(stored_page_files).to be_empty
    end

    it 'refuses a document that is not in the trash (deleting for good takes two steps)' do
      sign_in(manager)

      delete archive_trashed_document_path(document)

      expect(Archive::DocumentRecord.exists?(document.id)).to be(true)
      expect(response).to redirect_to(archive_document_path(document))
      expect(follow_message).to include('Najpierw przenieś dokument do kosza')
    end

    it 'does not let the office do it' do
      sign_in(office)
      trashed

      expect { delete archive_trashed_document_path(trashed) }.not_to change(Archive::DocumentRecord, :count)
      expect(response).to have_http_status(:found)
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      trashed

      expect { delete archive_trashed_document_path(trashed) }.not_to change(Archive::DocumentRecord, :count)
      expect(response.location).to include('/users/sign_in')
    end

    it 'redirects for a document that does not exist' do
      sign_in(manager)

      delete archive_trashed_document_path(id: 0)

      expect(response).to have_http_status(:found)
    end
  end

  describe 'the document screen' do
    it 'offers managers "Przenieś do kosza" for an active document' do
      sign_in(manager)

      get archive_document_path(document)

      form = page_html.css('form').find { |f| f['action'] == archive_document_path(document) && f.at_css('input[name="_method"][value="delete"]') }
      expect(form).to be_present
      expect(form['data-confirm']).to include('kosza')
    end

    it 'does not offer the office to delete' do
      sign_in(office)

      get archive_document_path(document)

      expect(response.body).not_to include('Przenieś do kosza')
    end

    it 'offers managers restore and removal for good for a trashed document' do
      sign_in(manager)

      get archive_document_path(trashed)

      actions = page_html.css('form').map { |f| [f['action'], f.at_css('input[name="_method"]')&.[]('value')] }
      expect(actions).to include([archive_trashed_document_path(trashed), 'patch'], [archive_trashed_document_path(trashed), 'delete'])
      expect(response.body).not_to include('Przenieś do kosza')
    end

    it 'links to the history for everybody who can see the document' do
      sign_in(office)

      get archive_document_path(document)

      expect(page_html.at_css("a[href='#{archive_document_history_path(document)}']")).to be_present
    end
  end
end
