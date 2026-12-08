# frozen_string_literal: true

require 'rails_helper'

# The "Podpowiedz" button of the document screen (step 14): the guesses from the text OCR read are shown in the edit
# form, nothing is saved until the person presses "Zapisz".
RSpec.describe 'Archive::Admin::DocumentSuggestions', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: nil) }
  let(:letter) do
    <<~TEXT
      Urząd Miasta Leszna
      BPiNW.1431.72.2026.PJ Leszno, dnia 29 kwietnia 2026 roku
      Szanowny Panie,
      uprzejmie informuję, że wniosek został rozpatrzony. Z poważaniem
    TEXT
  end

  def read_page(text: letter, status: :done, doc: document)
    page = create(:archive_page, document: doc)
    page.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch(status.to_s), ocr_text: text)
    page
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  def input(id)
    page_html.at_css("##{id}")
  end

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def follow_message
    follow_redirect!
    response.body
  end

  it 'is routed in Polish' do
    expect(archive_document_suggestion_path(document)).to eq("/archiwum/dokumenty/#{document.id}/podpowiedz")
  end

  describe 'GET (suggest from the text)' do
    context 'when signed in as the office and the page was read' do
      before do
        sign_in(office)
        read_page
      end

      it 'shows the edit form prefilled with what was found' do
        get archive_document_suggestion_path(document)

        expect(response).to have_http_status(:ok)
        expect(input('document_kind').at_css('option[selected]')['value']).to eq('letter')
        expect(input('document_title')['value']).to eq('Pismo - Urząd Miasta Leszna')
        expect(input('document_document_date')['value']).to eq('2026-04-29')
        expect(input('document_external_number')['value']).to eq('BPiNW.1431.72.2026.PJ')
        expect(input('document_counterparty_name')['value']).to eq('Urząd Miasta Leszna')
      end

      it 'sends the form to the normal update, so nothing is saved until "Zapisz"' do
        get archive_document_suggestion_path(document)

        form = page_html.at_css('form.archive-form')
        expect(form['action']).to eq(archive_document_path(document))
        expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
        expect(response.body).to include('Nic nie zostało jeszcze zapisane')
      end

      it 'saves nothing and writes no history' do
        before = [document.reload.attributes, document.versions.count]

        get archive_document_suggestion_path(document)

        expect([document.reload.attributes, document.versions.count]).to eq(before)
      end

      it 'highlights the fields that would change' do
        get archive_document_suggestion_path(document)

        highlighted = page_html.css('.archive-field--suggested').map { |field| field.at_css('input, select')['id'] }
        expect(highlighted).to match_array(%w[document_kind document_title document_document_date
                                              document_external_number document_counterparty_name])
        expect(page_html.at_css('#suggested_title').text).to include('Podpowiedź')
      end

      it 'does not highlight a field whose value is already the suggested one, and keeps the fields it knows nothing about' do
        document.update!(kind: :letter, author: 'Jan Nowak', internal_number: 'KW/7')

        get archive_document_suggestion_path(document)

        highlighted = page_html.css('.archive-field--suggested').map { |field| field.at_css('input, select')['id'] }
        expect(highlighted).not_to include('document_kind', 'document_author', 'document_internal_number')
        expect(input('document_author')['value']).to eq('Jan Nowak')
        expect(input('document_internal_number')['value']).to eq('KW/7')
      end

      it 'shows what the field was, so a suggestion never silently replaces something typed' do
        document.update!(title: 'Moje pismo', document_date: Date.new(2026, 1, 2))

        get archive_document_suggestion_path(document)

        expect(page_html.at_css('#suggested_title').text).to include('Było: Moje pismo')
        expect(page_html.at_css('#suggested_document_date').text).to include('Było: 02.01.2026')
        expect(page_html.at_css('#suggested_external_number').text).not_to include('Było')
      end

      it 'is private and never cached' do
        get archive_document_suggestion_path(document)

        expect(response.headers['Cache-Control']).to include('no-store')
      end

      it 'has a way back to the document screen' do
        get archive_document_suggestion_path(document)

        expect(page_html.at_css("a[href='#{archive_document_path(document)}']")).to be_present
      end
    end

    context 'with contractors and members that fit the name' do
      before do
        sign_in(office)
        read_page
      end

      let!(:leszno) { create(:settlement_contractor, name: 'Urząd Miasta Leszno') }

      it 'offers a one-tap choice for each, using the normal link endpoint' do
        get archive_document_suggestion_path(document)

        expect(response.body).to include('Urząd Miasta Leszno')
        form = page_html.css('form').find { |f| f['action'] == archive_document_counterparty_path(document) }
        expect(form.at_css('input[name="contractor_id"]')['value']).to eq(leszno.id.to_s)
      end

      it 'offers nothing when the document is already linked' do
        document.update!(contractor: create(:settlement_contractor, name: 'Inny'))

        get archive_document_suggestion_path(document)

        expect(page_html.css('form').map { |f| f['action'] }).not_to include(archive_document_counterparty_path(document))
      end
    end

    context 'when the text names a person' do
      it 'offers the member' do
        sign_in(office)
        read_page(text: "UMOWA O DZIEŁO\nzawarta pomiędzy Klubem Wysokogórskim Kraków, zwanym dalej Zamawiającym,\n" \
                        'a Panem Wojciechem Żółcińskim, zwanym dalej Wykonawcą')
        member = create(:user, first_name: 'Wojciech', last_name: 'Żółciński')

        get archive_document_suggestion_path(document)

        form = page_html.css('form').find { |f| f['action'] == archive_document_counterparty_path(document) }
        expect(form.at_css('input[name="user_id"]')['value']).to eq(member.id.to_s)
      end
    end

    context 'when nothing can be suggested yet' do
      before { sign_in(office) }

      it 'says the pages are still being read' do
        read_page(text: nil, status: :pending)

        get archive_document_suggestion_path(document)

        expect(response).to redirect_to(archive_document_path(document))
        expect(follow_message).to include('jeszcze czytane')
      end

      it 'says there is no text to read for a document without photos' do
        get archive_document_suggestion_path(document)

        expect(response).to redirect_to(archive_document_path(document))
        expect(follow_message).to include('Nie ma tekstu do podpowiedzi')
      end

      it 'says so when reading failed' do
        read_page(text: nil, status: :failed)

        get archive_document_suggestion_path(document)

        expect(follow_message).to include('Nie ma tekstu do podpowiedzi')
      end

      it 'says so when the text has nothing that looks like a document field' do
        read_page(text: '~ ~ ~')

        get archive_document_suggestion_path(document)

        expect(response).to redirect_to(archive_document_path(document))
        expect(follow_message).to include('Nic nie rozpoznano')
      end
    end

    context 'with a document in the trash' do
      before do
        read_page
        document.update!(deleted_at: Time.current)
      end

      %w[office_king admin].each do |role|
        it "tells #{role} it cannot be changed" do
          sign_in_with([role])

          get archive_document_suggestion_path(document)

          expect(response).to redirect_to(archive_document_path(document))
          expect(follow_message).to include('Dokument jest w koszu')
        end
      end

      it 'refuses the office' do
        sign_in(office)

        get archive_document_suggestion_path(document)

        expect(response).to have_http_status(:found)
        expect(response.body).not_to include('Urząd Miasta Leszna')
      end
    end

    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "refuses #{roles.empty? ? 'a plain member' : roles.first}" do
        read_page
        sign_in_with(roles)

        get archive_document_suggestion_path(document)

        expect(response).to have_http_status(:found)
        expect(response.body).not_to include('Urząd Miasta Leszna')
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      read_page

      get archive_document_suggestion_path(document)

      expect(response.location).to include('/users/sign_in')
    end

    it 'redirects for a document that does not exist' do
      sign_in(office)

      get archive_document_suggestion_path(document_id: 0)

      expect(response).to have_http_status(:found)
    end
  end

  describe 'the document screen' do
    before { sign_in(office) }

    it 'offers "Podpowiedz" when the text was read' do
      read_page

      get archive_document_path(document)

      link = page_html.at_css('#document-suggestion a.archive-button--primary')
      expect(link['href']).to eq(archive_document_suggestion_path(document))
      expect(link.text).to include('Podpowiedz')
    end

    it 'does not offer a suggestion while the page is being read, and says so' do
      read_page(text: nil, status: :pending)

      get archive_document_path(document)

      expect(page_html.at_css('#document-suggestion a.archive-button--primary')).to be_nil
      expect(page_html.at_css('#document-suggestion').text).to include('jeszcze czytane')
    end

    it 'explains that a document without photos cannot be read' do
      get archive_document_path(document)

      expect(page_html.at_css('#document-suggestion a.archive-button--primary')).to be_nil
      expect(page_html.at_css('#document-suggestion').text).to include('Dodaj zdjęcie')
    end

    it 'explains that nothing could be read from the photos' do
      read_page(text: nil, status: :failed)

      get archive_document_path(document)

      expect(page_html.at_css('#document-suggestion a.archive-button--primary')).to be_nil
      expect(page_html.at_css('#document-suggestion').text).to include('Nie udało się odczytać')
    end

    it 'is not offered for a document in the trash' do
      read_page
      document.update!(deleted_at: Time.current)
      sign_in_with(['office_king'])

      get archive_document_path(document)

      expect(page_html.at_css('#document-suggestion')).to be_nil
    end

    it 'shows on each page card whether its text was read' do
      done = read_page
      pending_page = read_page(text: nil, status: :pending)
      failed = read_page(text: nil, status: :failed)
      pdf = read_page(text: nil, status: :skipped)
      pdf.update_columns(content_type: 'application/pdf')

      get archive_document_path(document)

      expect(page_html.at_css("#page-#{done.id}").text).to include('Tekst odczytany')
      expect(page_html.at_css("#page-#{pending_page.id}").text).to include('Czytanie tekstu')
      expect(page_html.at_css("#page-#{failed.id}").text).to include('Nie udało się odczytać tekstu')
      expect(page_html.at_css("#page-#{pdf.id}").text).not_to match(/tekst/i)
    end
  end
end
