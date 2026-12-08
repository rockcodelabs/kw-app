# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::PageRecord, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:document).class_name('Archive::DocumentRecord') }
  end

  describe 'ocr_status' do
    it 'defines pending, done, failed and skipped' do
      expect(described_class.ocr_statuses).to eq('pending' => 0, 'done' => 1, 'failed' => 2, 'skipped' => 3)
    end

    it 'starts pending' do
      expect(described_class.new).to be_ocr_pending
    end
  end

  describe 'validations' do
    it 'requires a file' do
      page = build(:archive_page, file: nil)

      expect(page).not_to be_valid
      expect(page.errors[:file]).to be_present
    end

    it 'does not require OCR text' do
      expect(build(:archive_page, ocr_text: nil)).to be_valid
    end

    it 'accepts up to 20 pages per document' do
      document = create(:archive_document)
      create_list(:archive_page, 19, document: document)

      expect(build(:archive_page, document: document)).to be_valid
    end

    it 'rejects the 21st page of a document' do
      document = create(:archive_document)
      create_list(:archive_page, 20, document: document)
      extra = build(:archive_page, document: document)

      expect(extra).not_to be_valid
      expect(extra.errors[:base].first).to include('20')
    end

    it 'counts the limit per document' do
      create_list(:archive_page, 20, document: create(:archive_document))

      expect(build(:archive_page, document: create(:archive_document))).to be_valid
    end

    it 'does not block editing an existing page of a full document' do
      document = create(:archive_document)
      pages = create_list(:archive_page, 20, document: document)

      expect(pages.first.update(ocr_status: :done)).to be(true)
    end
  end

  describe 'position' do
    it 'defaults to 0' do
      expect(described_class.new.position).to eq(0)
    end
  end

  describe 'reading the text on the page (local OCR)' do
    let(:worker) { Archive::Workers::ExtractPageTextWorker }

    before { worker.clear }

    it 'queues the reading of a new photo once the page is saved' do
      page = create(:archive_page)

      expect(worker.jobs.map { |job| job['args'] }).to eq([[page.id, 0]])
    end

    it 'starts as pending' do
      expect(create(:archive_page).ocr_status).to eq('pending')
    end

    it 'skips a PDF without queueing anything' do
      pdf = Tempfile.new(['letter', '.pdf'])
      pdf.write("%PDF-1.4\n%%EOF\n")
      pdf.close
      page = create(:archive_page, file: Rack::Test::UploadedFile.new(pdf.path, 'application/pdf'))

      expect(page.reload.ocr_status).to eq('skipped')
      expect(worker.jobs).to be_empty
    ensure
      pdf&.unlink
    end

    it 'does not queue again when the page is only changed' do
      page = create(:archive_page)
      worker.clear

      page.update!(position: 9)

      expect(worker.jobs).to be_empty
    end

    it 'queues nothing for a page that was not saved' do
      build(:archive_page).valid?

      expect(worker.jobs).to be_empty
    end

    it 'does not fail the upload when the queue (Redis) is down, and logs it' do
      allow(worker).to receive(:perform_async).and_raise(RedisClient::CannotConnectError, 'down')
      allow(Rails.logger).to receive(:error)

      page = nil
      expect { page = create(:archive_page) }.not_to raise_error

      expect(page).to be_persisted
      expect(page.ocr_status).to eq('pending')
      expect(Rails.logger).to have_received(:error).with(/ExtractPageText.*page #{page.id}/)
    end
  end

  describe '#ocr_label (what the page card says about reading the text)' do
    it 'has a Polish label for every status that needs one' do
      expect(build(:archive_page, ocr_status: :pending).ocr_label).to eq('Czytanie tekstu...')
      expect(build(:archive_page, ocr_status: :done).ocr_label).to eq('Tekst odczytany')
      expect(build(:archive_page, ocr_status: :failed).ocr_label).to eq('Nie udało się odczytać tekstu')
    end

    it 'has none for a PDF (it is not read)' do
      expect(build(:archive_page, ocr_status: :skipped).ocr_label).to be_nil
    end
  end
end
