# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Workers::ExtractPageTextWorker do
  subject(:worker) { described_class.new }

  let(:document) { create(:archive_document) }
  let(:page) { create(:archive_page, document: document).reload }
  let(:extractor) { instance_double(Archive::TextExtractor) }
  let(:text) { 'UMOWA O DZIEŁO nr UM/12/2026' }

  before do
    allow(Archive::TextExtractor).to receive(:new).and_return(extractor)
    page # saving a photo queues its own reading; start each example with an empty queue
    Sidekiq::Worker.clear_all
  end

  def run(id = page.id, attempt = 0)
    worker.perform(id, attempt)
  end

  def status(name)
    Archive::PageRecord.ocr_statuses.fetch(name)
  end

  it 'is queued on the low priority ocr queue' do
    expect(described_class.get_sidekiq_options['queue'].to_s).to eq('ocr')
  end

  describe 'reading a page' do
    before { allow(extractor).to receive(:call).and_return(Dry::Monads::Success(text)) }

    it 'stores the text and marks the page done' do
      run

      expect(page.reload).to have_attributes(ocr_text: text, ocr_status: 'done')
    end

    it 'hands the extractor the stored photo (what the app serves), read through the file store' do
      run

      expect(extractor).to have_received(:call).with(data: File.binread(page.file.path))
    end

    it 'does not change the stored file or anything but the text and status' do
      before = page.attributes.except('ocr_text', 'ocr_status', 'updated_at')
      path = page.file.path

      run

      expect(page.reload.attributes.except('ocr_text', 'ocr_status', 'updated_at')).to eq(before)
      expect(File).to exist(path)
    end

    it 'does nothing for a page that was deleted meanwhile' do
      id = page.id
      page.destroy

      expect { run(id) }.not_to raise_error
      expect(extractor).not_to have_received(:call)
    end

    it 'does nothing for a page that was already read, so a repeated job is harmless' do
      page.update_columns(ocr_status: status('done'), ocr_text: 'stary tekst')

      run

      expect(extractor).not_to have_received(:call)
      expect(page.reload.ocr_text).to eq('stary tekst')
    end

    it 'does nothing for a page that was skipped or failed earlier' do
      %w[skipped failed].each do |name|
        page.update_columns(ocr_status: status(name))

        run

        expect(extractor).not_to have_received(:call)
      end
    end

    it 'does not touch the document' do
      expect { run }.not_to(change { document.reload.updated_at })
    end
  end

  describe 'a PDF page' do
    it 'is skipped without being read' do
      page.update_columns(content_type: 'application/pdf')

      run

      expect(page.reload.ocr_status).to eq('skipped')
      expect(page.ocr_text).to be_nil
    end
  end

  describe 'when reading fails' do
    %i[failed timeout not_installed].each do |reason|
      it "marks the page failed after #{reason}, and keeps the document usable" do
        allow(extractor).to receive(:call).and_return(Dry::Monads::Failure(reason))

        expect { run }.not_to raise_error

        expect(page.reload).to have_attributes(ocr_status: 'failed', ocr_text: nil)
        expect(document.reload).to be_persisted
      end
    end

    %i[failed timeout not_installed].each do |reason|
      it "logs why the page was not read (#{reason}), so a failed page can be understood" do
        allow(extractor).to receive(:call).and_return(Dry::Monads::Failure(reason))
        allow(Rails.logger).to receive(:warn)

        run

        expect(Rails.logger).to have_received(:warn).with("[ExtractPageText] page #{page.id}: not read (#{reason})")
      end
    end

    it 'logs the reason when the stored file cannot be read' do
      allow_any_instance_of(Archive::FileStore).to receive(:read).and_return(Dry::Monads::Failure(:storage_error))
      allow(Rails.logger).to receive(:warn)

      run

      expect(Rails.logger).to have_received(:warn).with("[ExtractPageText] page #{page.id}: not read (storage_error)")
    end

    it 'marks the page failed when its file is gone' do
      FileUtils.rm(page.file.path)
      allow(extractor).to receive(:call)

      run

      expect(page.reload.ocr_status).to eq('failed')
      expect(extractor).not_to have_received(:call)
    end

    it 'marks the page failed when the storage cannot be reached' do
      allow_any_instance_of(Archive::FileStore).to receive(:read).and_return(Dry::Monads::Failure(:storage_error))
      allow(extractor).to receive(:call)

      run

      expect(page.reload.ocr_status).to eq('failed')
    end

    it 'marks the page failed on an unexpected error instead of retrying forever, and logs it' do
      allow(extractor).to receive(:call).and_raise(StandardError, 'boom')
      allow(Rails.logger).to receive(:error)

      expect { run }.not_to raise_error

      expect(page.reload.ocr_status).to eq('failed')
      expect(Rails.logger).to have_received(:error).with(/ExtractPageText.*page #{page.id}.*boom/)
    end

    it 'never writes the text of a page into the log' do
      allow(extractor).to receive(:call).and_raise(StandardError, 'boom')
      logged = []
      allow(Rails.logger).to receive(:error) { |message| logged << message }
      page.update_columns(ocr_text: 'TAJNY TEKST')

      run

      expect(logged.join).not_to include('TAJNY TEKST')
    end
  end

  describe 'with the real programs' do
    before do
      installed = system('tesseract', '--version', out: File::NULL, err: File::NULL)
      skip 'tesseract is not installed here' unless installed
      allow(Archive::TextExtractor).to receive(:new).and_call_original
    end

    it 'reads an uploaded phone photo and stores its text with the page' do
      upload = Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/archive_text_phone.jpg').to_s,
                                            'image/jpeg')
      real_page = create(:archive_page, document: document, file: upload).reload
      expect(real_page.ocr_status).to eq('pending')

      worker.perform(real_page.id)

      expect(real_page.reload.ocr_status).to eq('done')
      expect(real_page.ocr_text).to include('UMOWA').and match(/2026/)
    ensure
      real_page&.file&.remove!
    end
  end

  describe 'one page at a time (the server is small)' do
    before { allow(extractor).to receive(:call).and_return(Dry::Monads::Success(text)) }

    it 'tries again later while another page is being read, without reading' do
      allow(Archive::OcrLock).to receive(:with).and_return(false)

      run

      expect(extractor).not_to have_received(:call)
      expect(page.reload.ocr_status).to eq('pending')
      expect(described_class.jobs.size).to eq(1)
      expect(described_class.jobs.first['args']).to eq([page.id, 1])
      expect(described_class.jobs.first['at']).to be > Time.now.to_f
    end

    it 'gives up and marks the page failed after many tries' do
      allow(Archive::OcrLock).to receive(:with).and_return(false)

      run(page.id, described_class::MAX_LOCK_TRIES)

      expect(page.reload.ocr_status).to eq('failed')
      expect(described_class.jobs).to be_empty
    end

    it 'reads inside the lock' do
      order = []
      allow(Archive::OcrLock).to receive(:with) do |&block|
        order << :locked
        block.call
        true
      end
      allow(extractor).to receive(:call) do
        order << :read
        Dry::Monads::Success(text)
      end

      run

      expect(order).to eq(%i[locked read])
    end

    it 'does not queue anything when it got the lock' do
      run

      expect(described_class.jobs).to be_empty
    end

    it 'checks again inside the lock, so a duplicate job does not read the page twice' do
      allow(Archive::OcrLock).to receive(:with) do |&block|
        # another job finished this page while this one waited for the lock
        Archive::PageRecord.where(id: page.id).update_all(ocr_status: status('done'), ocr_text: 'już przeczytane')
        block.call
        true
      end

      run

      expect(extractor).not_to have_received(:call)
      expect(page.reload.ocr_text).to eq('już przeczytane')
    end
  end
end
