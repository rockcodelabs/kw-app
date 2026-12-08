# frozen_string_literal: true

require 'rails_helper'

# "Odczytaj ponownie" on the card of a page whose text could not be read.
RSpec.describe 'Archive::Admin::DocumentPageReadings', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let(:page) { create(:archive_page, document: document) }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def mark(record, name, text: nil)
    record.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch(name.to_s), ocr_text: text)
  end

  def follow_message
    follow_redirect!
    response.body
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  before do
    page
    Sidekiq::Worker.clear_all
  end

  it 'is routed in Polish' do
    expect(archive_document_page_reading_path(document, page))
      .to eq("/archiwum/dokumenty/#{document.id}/strony/#{page.id}/odczyt")
  end

  describe 'POST (read the page again)' do
    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'queues the reading of a failed page and goes back to the document' do
        mark(page, :failed)

        post archive_document_page_reading_path(document, page)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(page.reload.ocr_status).to eq('pending')
        expect(Archive::Workers::ExtractPageTextWorker.jobs.map { |job| job['args'] }).to eq([[page.id, 0]])
        expect(follow_message).to include('Czytanie tekstu uruchomione')
      end

      it 'says so for a page that was not failed, and changes nothing' do
        mark(page, :done, text: 'Umowa')

        post archive_document_page_reading_path(document, page)

        expect(response).to redirect_to(archive_document_path(document))
        expect(follow_message).to include('Ta strona nie wymaga ponownego czytania')
        expect(page.reload).to have_attributes(ocr_status: 'done', ocr_text: 'Umowa')
        expect(Archive::Workers::ExtractPageTextWorker.jobs).to be_empty
      end

      it 'says so for a page that does not belong to the document' do
        other = create(:archive_page)
        mark(other, :failed)

        post archive_document_page_reading_path(document, other)

        expect(follow_message).to include('Nie ma takiej strony')
        expect(other.reload.ocr_status).to eq('failed')
      end

      it 'redirects for a document that does not exist' do
        post archive_document_page_reading_path(document_id: 0, page_id: page.id)

        expect(response).to have_http_status(:found)
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot be changed" do
        mark(page, :failed)
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        post archive_document_page_reading_path(document, page)

        expect(follow_message).to include('Dokument jest w koszu')
        expect(page.reload.ocr_status).to eq('failed')
      end
    end

    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first}" do
        mark(page, :failed)
        sign_in_with(roles)

        post archive_document_page_reading_path(document, page)

        expect(response).to have_http_status(:found)
        expect(page.reload.ocr_status).to eq('failed')
        expect(Archive::Workers::ExtractPageTextWorker.jobs).to be_empty
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      mark(page, :failed)

      post archive_document_page_reading_path(document, page)

      expect(response.location).to include('/users/sign_in')
      expect(page.reload.ocr_status).to eq('failed')
    end
  end

  describe 'the document screen' do
    before { sign_in(office) }

    def reread_forms
      page_html.css('form').select { |form| form['action'] == archive_document_page_reading_path(document, page) }
    end

    it 'offers "Odczytaj ponownie" on a failed page only' do
      mark(page, :failed)
      get archive_document_path(document)
      expect(reread_forms.size).to eq(1)
      expect(response.body).to include('Odczytaj ponownie')

      %i[done pending skipped].each do |state|
        mark(page, state)
        get archive_document_path(document)
        expect(reread_forms).to be_empty
      end
    end

    it 'does not offer it for a document in the trash' do
      mark(page, :failed)
      document.update!(deleted_at: Time.current)
      sign_in_with(['office_king'])

      get archive_document_path(document)

      expect(reread_forms).to be_empty
    end
  end
end
