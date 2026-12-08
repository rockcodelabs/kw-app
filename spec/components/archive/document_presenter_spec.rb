# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::DocumentPresenter do
  def present(document)
    described_class.new(document)
  end

  it 'delegates everything else to the document' do
    document = build(:archive_document, internal_number: 'KW/1')

    expect(present(document).internal_number).to eq('KW/1')
    expect(present(document)).to be_a(SimpleDelegator)
  end

  describe '#title_text' do
    it 'is the title, or a fallback for a quick capture' do
      expect(present(build(:archive_document, title: 'Umowa o dzieło')).title_text).to eq('Umowa o dzieło')
      expect(present(build(:archive_document, title: nil)).title_text).to eq('Bez tytułu')
      expect(present(build(:archive_document, title: '  ')).title_text).to eq('Bez tytułu')
    end
  end

  describe '#counterparty_label and #counterparty_source' do
    it 'names the contractor' do
      presenter = present(build(:archive_document, contractor: build(:settlement_contractor, name: 'ACME')))

      expect([presenter.counterparty_label, presenter.counterparty_source]).to eq(['ACME', :contractor])
    end

    it 'names the member' do
      member = build(:user, first_name: 'Jan', last_name: 'Kowalski')
      presenter = present(build(:archive_document, member: member))

      expect([presenter.counterparty_label, presenter.counterparty_source]).to eq(['Jan Kowalski', :member])
    end

    it 'falls back to the name written on the document, marked as a hint' do
      presenter = present(build(:archive_document, counterparty_name: 'Urząd Miasta Leszna'))

      expect([presenter.counterparty_label, presenter.counterparty_source]).to eq(['Urząd Miasta Leszna', :hint])
    end

    it 'prefers a real link over the hint' do
      contractor = build(:settlement_contractor, name: 'ACME')
      presenter = present(build(:archive_document, counterparty_name: 'Stare', contractor: contractor))

      expect(presenter.counterparty_source).to eq(:contractor)
    end

    it 'has nothing for an unlinked document' do
      presenter = present(build(:archive_document))

      expect([presenter.counterparty_label, presenter.counterparty_source]).to eq([nil, nil])
      expect(presenter).to be_unlinked
    end

    it 'is not unlinked once a contractor or member is set, hint or not' do
      expect(present(build(:archive_document, :with_contractor))).not_to be_unlinked
      expect(present(build(:archive_document, :with_member))).not_to be_unlinked
      expect(present(build(:archive_document, counterparty_name: 'X'))).to be_unlinked
    end
  end

  describe '#date_text' do
    it 'formats the document date day first' do
      expect(present(build(:archive_document, document_date: Date.new(2026, 3, 2))).date_text).to eq('02.03.2026')
    end

    it 'is nil without a date' do
      expect(present(build(:archive_document)).date_text).to be_nil
    end
  end

  describe '#numbers' do
    it 'lists the numbers that are set, with their meaning' do
      document = build(:archive_document, internal_number: 'KW/12/2026', external_number: 'UM/7/2026')

      expect(present(document).numbers).to eq(['Nr KW: KW/12/2026', 'Nr zewn.: UM/7/2026'])
    end

    it 'skips the missing ones' do
      expect(present(build(:archive_document, external_number: 'UM/7')).numbers).to eq(['Nr zewn.: UM/7'])
      expect(present(build(:archive_document)).numbers).to eq([])
    end
  end

  describe 'pages' do
    let(:document) { create(:archive_document) }

    it 'counts the pages' do
      create_list(:archive_page, 2, document: document)

      expect(present(document.reload).page_count).to eq(2)
    end

    it 'uses the first image page as the cover' do
      first = create(:archive_page, document: document, position: 1)
      create(:archive_page, document: document, position: 2)

      expect(present(document.reload).cover_page).to eq(first.reload)
    end

    it 'skips a PDF in front of the first photo, and has no cover when there are only PDFs' do
      pdf = create(:archive_page, document: document, position: 1)
      pdf.update_columns(content_type: 'application/pdf')
      expect(present(document.reload).cover_page).to be_nil
      expect(present(document).first_page.id).to eq(pdf.id)

      photo = create(:archive_page, document: document, position: 2)
      expect(present(document.reload).cover_page).to eq(photo.reload)
    end

    it 'has no cover and no first page for a document without pages' do
      expect(present(document).cover_page).to be_nil
      expect(present(document).first_page).to be_nil
      expect(present(document).page_count).to eq(0)
    end

    it 'uses the preloaded pages, without a query per document' do
      create_list(:archive_page, 2, document: document)
      loaded = Archive::DocumentRecord.preload(:pages).find(document.id)
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        presenter = present(loaded)
        [presenter.page_count, presenter.cover_page, presenter.first_page]
      end

      expect(queries).to eq(0)
    end
  end

  describe '#photo_pages' do
    let(:document) { create(:archive_document) }

    it 'are the pages that are photos, in order, without the PDFs' do
      first = create(:archive_page, document: document, position: 1)
      pdf = create(:archive_page, document: document, position: 2)
      pdf.update_columns(content_type: 'application/pdf')
      third = create(:archive_page, document: document, position: 3)

      expect(present(document.reload).photo_pages).to eq([first, third])
    end

    it 'are empty for a document without photos' do
      expect(present(document).photo_pages).to eq([])
    end

    it 'number the pages like the page cards do, counting the PDFs too' do
      create(:archive_page, document: document, position: 1).update_columns(content_type: 'application/pdf')
      photo = create(:archive_page, document: document, position: 2)

      expect(present(document.reload).page_number(photo)).to eq(2)
    end
  end

  describe '#ocr_state (can the text of the first pages be suggested from?)' do
    let(:document) { create(:archive_document) }

    def add_page(status:, text: nil, position: nil)
      page = create(:archive_page, { document: document }.merge(position ? { position: position } : {}))
      page.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch(status.to_s), ocr_text: text)
      page
    end

    def state
      present(document.reload).ocr_state
    end

    it 'is :none without photo pages (no pages, or only PDFs)' do
      expect(state).to eq(:none)

      pdf = add_page(status: :skipped)
      pdf.update_columns(content_type: 'application/pdf')
      expect(state).to eq(:none)
    end

    it 'is :pending while the first photo page is still being read' do
      add_page(status: :pending)

      expect(state).to eq(:pending)
    end

    it 'is :ready when a read page has text' do
      add_page(status: :done, text: 'Umowa o dzieło')

      expect(state).to eq(:ready)
    end

    it 'is :empty when the pages were read but there is nothing to use (failed or blank)' do
      add_page(status: :failed)
      add_page(status: :done, text: "  \n", position: 99)

      expect(state).to eq(:empty)
    end

    it 'looks only at the first two photo pages, like the suggestion does' do
      add_page(status: :failed, position: 1)
      add_page(status: :failed, position: 2)
      add_page(status: :done, text: 'Umowa', position: 3)

      expect(state).to eq(:empty)
    end
  end
end
