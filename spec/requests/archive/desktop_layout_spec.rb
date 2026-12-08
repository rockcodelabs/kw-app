# frozen_string_literal: true

require 'rails_helper'

# The desktop layout of the archive pages: a big photo viewer next to tabs. The markup is the same on a phone, where
# the stylesheet shows it as one column (no viewer, no tabs). The layout itself is checked in a browser.
RSpec.describe 'Archive desktop layout', type: :request do
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    stub_const('ENV', ENV.to_h.merge('OPENAI_API_KEY' => 'test-key'))
  end

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:manager) { create(:user, :with_membership, roles: ['office_king']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let!(:photo) { create(:archive_page, document: document, position: 1) }

  def page_html
    Nokogiri::HTML(response.body)
  end

  def nav_links
    page_html.css('.archive-shell__nav a').to_h { |a| [a.text.strip, a['href']] }
  end

  describe 'the main layout' do
    it 'uses the top bar of the application, with the archive link, and not a separate shell' do
      sign_in(office)

      get archive_documents_path

      expect(page_html.at_css('.top-bar')).to be_present
      expect(page_html.css('.top-bar a').map { |a| a['href'] }).to include(archive_root_path)
      expect(page_html.at_css('.archive-shell__header')).to be_nil
    end

    it 'loads the archive style and script on top of it' do
      sign_in(office)

      get archive_documents_path

      expect(page_html.css('link[rel="stylesheet"]').map { |l| l['href'] }).to include(a_string_matching(%r{/archive}))
    end

    it 'keeps the same top bar on a document and on the add page' do
      sign_in(office)

      [archive_document_path(document), new_archive_document_path, archive_document_history_path(document)].each do |path|
        get path
        expect(page_html.at_css('.top-bar')).to be_present, "no top bar on #{path}"
      end
    end

    it 'has the list buttons of the contracts page: add for the office, the trash only for office_king' do
      sign_in(office)
      get archive_documents_path
      buttons = page_html.css('a.button').to_h { |a| [a.text.strip, a['href']] }
      expect(buttons).to include('Dodaj dokument' => new_archive_document_path)
      expect(buttons).not_to have_key('Usunięte')

      sign_in(manager)
      get archive_documents_path
      buttons = page_html.css('a.button').to_h { |a| [a.text.strip, a['href']] }
      expect(buttons).to include('Usunięte' => archive_trashed_documents_path)
    end
  end

  describe 'the document screen' do
    before { sign_in(office) }

    it 'has the photo viewer and the details side by side' do
      get archive_document_path(document)

      layout = page_html.at_css('.archive-layout')
      expect(layout.at_css('.archive-layout__viewer #document-viewer')).to be_present
      expect(layout.at_css('.archive-layout__details')).to be_present
    end

    it 'has tabs for the data, the links and the pages, each pointing at its panel, and the data first' do
      get archive_document_path(document)

      tabs = page_html.css('.archive-layout__details [role="tablist"] [role="tab"]')
      expect(tabs.map { |tab| tab.text.strip }).to eq(%w[Dane Powiązania Strony Tekst])
      expect(tabs.map { |tab| tab['aria-selected'] }).to eq(%w[true false false false])
      tabs.each do |tab|
        panel = page_html.at_css("##{tab['aria-controls']}")
        expect(panel['role']).to eq('tabpanel')
        expect(panel['aria-labelledby']).to eq(tab['id'])
      end
    end

    it 'puts every card in the panel of its tab' do
      get archive_document_path(document)

      expect(page_html.at_css('#tab-dane #document-suggestion')).to be_present
      expect(page_html.at_css('#tab-dane #document-fields')).to be_present
      expect(page_html.at_css('#tab-powiazania #document-counterparty')).to be_present
      expect(page_html.at_css('#tab-powiazania #document-contracts')).to be_present
      expect(page_html.at_css('#tab-strony #document-pages')).to be_present
    end

    it 'links the history and the list in the header, like the contracts page has its buttons' do
      get archive_document_path(document)

      buttons = page_html.css('a.button').to_h { |a| [a.text.strip, a['href']] }
      expect(buttons).to include('Historia zmian' => archive_document_history_path(document),
                                 '← Archiwum' => archive_documents_path)
    end

    it 'has a tab with the text the OCR read, next to the photo' do
      photo.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('done'), ocr_text: "UMOWA O DZIEŁO\nnr 12/2026")

      get archive_document_path(document)

      text = page_html.at_css('#tab-tekst #document-text')
      expect(text.at_css("#page-text-#{photo.id}").text).to include('Strona 1', 'Tekst odczytany')
      expect(text.at_css('pre').text).to include('UMOWA O DZIEŁO', 'nr 12/2026')
    end

    it 'says why there is no text yet, or when reading failed' do
      photo.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('pending'))
      get archive_document_path(document)
      expect(page_html.at_css('#document-text').text).to include('jeszcze czytany')

      photo.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('failed'))
      get archive_document_path(document)
      expect(page_html.at_css('#document-text').text).to include('Nie udało się odczytać')
    end

    it 'does not show the text of a document to somebody who may not open it' do
      photo.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('done'), ocr_text: 'TAJNY TEKST')
      document.update!(deleted_at: Time.current)

      get archive_document_path(document)

      expect(response.body).not_to include('TAJNY TEKST')
    end

    it 'keeps the delete section outside the tabs, so it is always there' do
      sign_in(manager)

      get archive_document_path(document)

      expect(page_html.at_css('.archive-layout__details > #document-trash')).to be_present
      expect(page_html.at_css('[role="tabpanel"] #document-trash')).to be_nil
    end

    it 'does not offer tabs that make no sense for a document in the trash, but keeps the same layout' do
      document.update!(deleted_at: Time.current)
      sign_in(manager)

      get archive_document_path(document)

      expect(page_html.at_css('.archive-layout__viewer #document-viewer')).to be_present
      expect(page_html.at_css('#tab-dane #document-fields')).to be_present
    end

    it 'lets the long fields take the whole width of the form' do
      get archive_document_path(document)

      wide = page_html.css('#document-fields .archive-field--wide input').map { |field| field['id'] }
      expect(wide).to match_array(%w[document_title document_author document_counterparty_name])
    end
  end

  describe 'the photo viewer' do
    before { sign_in(office) }

    def viewer
      page_html.at_css('#document-viewer')
    end

    it 'shows the first page big on a wide screen and the small thumbnail where the viewer is hidden' do
      get archive_document_path(document)

      picture = viewer.at_css('.archive-viewer__stage picture')
      expect(picture.at_css('source')['media']).to eq('(min-width: 64rem)')
      expect(picture.at_css('source')['srcset']).to eq(archive_document_page_file_path(document, photo))
      expect(picture.at_css('img')['src']).to eq(archive_document_page_file_path(document, photo, version: 'thumb'))
      expect(picture.at_css('img')['alt']).to eq('Strona 1')
    end

    it 'says which page it is showing and links the original in a new tab' do
      get archive_document_path(document)

      expect(viewer.at_css('[data-viewer-label]').text).to eq('Strona 1 z 1')
      link = viewer.at_css('a[data-viewer-open]')
      expect(link['href']).to eq(archive_document_page_file_path(document, photo))
      expect(link['target']).to eq('_blank')
      expect(link['rel']).to include('noopener')
    end

    it 'has no previous and next buttons for a single page' do
      get archive_document_path(document)

      expect(viewer.at_css('[data-viewer-prev]')).to be_nil
      expect(viewer.at_css('[data-viewer-next]')).to be_nil
    end

    context 'with several pages' do
      let!(:second) { create(:archive_page, document: document, position: 2) }
      let!(:pdf) do
        create(:archive_page, document: document, position: 3).tap { |page| page.update_columns(content_type: 'application/pdf') }
      end

      it 'has a thumbnail for every photo page, the first one current, each with the data to show it big' do
        get archive_document_path(document)

        thumbs = viewer.css('.archive-viewer__thumbs a')
        expect(thumbs.size).to eq(2)
        expect(thumbs.map { |a| a['href'] }).to eq([photo, second].map { |p| archive_document_page_file_path(document, p) })
        expect(thumbs.map { |a| a['aria-current'] }).to eq(['true', nil])
        expect(thumbs.map { |a| a['data-viewer-page'] }).to eq(%w[1 2])
        expect(thumbs.last['data-viewer-thumb']).to eq(archive_document_page_file_path(document, second, version: 'thumb'))
      end

      it 'counts the photo pages only (a PDF is not shown in the viewer)' do
        get archive_document_path(document)

        expect(viewer.at_css('[data-viewer-label]').text).to eq('Strona 1 z 2')
      end

      it 'has previous and next buttons' do
        get archive_document_path(document)

        expect(viewer.at_css('button[data-viewer-prev]')).to be_present
        expect(viewer.at_css('button[data-viewer-next]')).to be_present
      end

      it 'loads only the first big image at once' do
        get archive_document_path(document)

        expect(viewer.css('.archive-viewer__thumbs img').map { |img| img['loading'] }).to all(eq('lazy'))
      end
    end

    it 'keeps a PDF page out of the viewer but in the pages tab, as a download' do
      pdf = create(:archive_page, document: document, position: 2)
      pdf.update_columns(content_type: 'application/pdf')

      get archive_document_path(document)

      expect(viewer.css('.archive-viewer__thumbs a').size).to eq(1)
      expect(page_html.at_css("#tab-strony #page-#{pdf.id}").text).to include('Pobierz PDF')
    end

    it 'says there is no photo when the document has none, and where to add one' do
      empty = create(:archive_document)

      get archive_document_path(empty)

      expect(page_html.at_css('#document-viewer').text).to include('Brak zdjęcia')
      expect(page_html.at_css('#document-viewer picture')).to be_nil
    end
  end

  describe 'the suggestion pages' do
    before do
      sign_in(office)
      photo.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('done'),
                           ocr_text: "Kraków, 12.03.2026 r.\nUMOWA O DZIEŁO nr UM/12/2026")
    end

    it 'show the photo next to the form, so a suggestion can be checked against the page' do
      get archive_document_suggestion_path(document)

      expect(response).to have_http_status(:ok)
      layout = page_html.at_css('.archive-layout')
      expect(layout.at_css('.archive-layout__viewer picture')).to be_present
      expect(layout.at_css('.archive-layout__details form.archive-form')).to be_present
    end

    it 'have no buttons in the viewer: it only shows' do
      get archive_document_suggestion_path(document)

      expect(page_html.at_css('.archive-layout__viewer').css('form')).to be_empty
    end

    it 'do the same for the AI suggestion' do
      stub_request(:post, 'https://api.openai.com/v1/responses').to_return(
        body: { status: 'completed',
                output: [{ type: 'message', role: 'assistant',
                           content: [{ type: 'output_text',
                                       text: { kind: 'agreement', title: 'Umowa', author: nil, document_date: nil,
                                               external_number: nil, counterparty_name: nil }.to_json }] }] }.to_json
      )

      post archive_document_ai_suggestion_path(document)

      expect(page_html.at_css('.archive-layout__viewer picture')).to be_present
      expect(page_html.at_css('.archive-layout__details form.archive-form')).to be_present
    end
  end

  describe 'the list and the add page' do
    before { sign_in(office) }

    it 'lays the filters out in blocks that can become one row' do
      get archive_documents_path

      expect(page_html.at_css('form.archive-filters .archive-filters__search')).to be_present
      expect(page_html.at_css('form.archive-filters .archive-filters__actions')).to be_present
    end

    it 'says "Wybierz pliki" for a mouse and "Zrób zdjęcie" for a finger, and mentions drag and drop' do
      get new_archive_document_path

      label = page_html.at_css('label[for="document_files"]')
      expect(label.at_css('.archive-for-touch').text).to eq('Zrób zdjęcie')
      expect(label.at_css('.archive-for-mouse').text).to eq('Wybierz pliki')
      expect(page_html.at_css('.archive-for-mouse.archive-hint').text).to include('Przeciągnij')
      expect(page_html.at_css('form[data-upload-form]')['data-dropzone']).to eq('true')
    end

    it 'does the same for adding a page to a document' do
      get archive_document_path(document)

      label = page_html.at_css('label[for="add_pages_files"]')
      expect(label.at_css('.archive-for-touch').text).to eq('Dodaj stronę')
      expect(label.at_css('.archive-for-mouse').text).to eq('Wybierz pliki')
    end
  end
end
