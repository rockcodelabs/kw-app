# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::RereadPage do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }
  let(:page) { create(:archive_page, document: document) }

  def set_status(record, name, text: nil)
    record.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch(name.to_s), ocr_text: text)
  end

  before do
    page
    Sidekiq::Worker.clear_all
  end

  context 'with a page that could not be read' do
    before { set_status(page, :failed) }

    it 'puts the page back to pending and queues the reading' do
      result = operation.call(document: document, page_id: page.id)

      expect(result).to be_success
      expect(page.reload).to have_attributes(ocr_status: 'pending', ocr_text: nil)
      expect(Archive::Workers::ExtractPageTextWorker.jobs.map { |job| job['args'] }).to eq([[page.id, 0]])
    end

    it 'accepts the id as a string (it comes from the URL)' do
      expect(operation.call(document: document, page_id: page.id.to_s)).to be_success
    end

    it 'changes nothing but the status and the text, and not the document or its history' do
      versions = document.versions.count
      before = document.reload.attributes

      operation.call(document: document, page_id: page.id)

      expect(document.reload.attributes).to eq(before)
      expect(document.versions.count).to eq(versions)
    end

    it 'still succeeds when the queue is down: the page stays pending for rake archive:requeue_ocr' do
      allow(Archive::Workers::ExtractPageTextWorker).to receive(:perform_async).and_raise(RedisClient::CannotConnectError)
      allow(Rails.logger).to receive(:error)

      expect(operation.call(document: document, page_id: page.id)).to be_success
      expect(page.reload.ocr_status).to eq('pending')
      expect(Rails.logger).to have_received(:error).with(/ExtractPageText.*page #{page.id}.*could not queue/)
    end
  end

  %i[done pending skipped].each do |state|
    it "refuses a page that is #{state} (only a failed page is read again)" do
      set_status(page, state, text: 'Umowa')

      result = operation.call(document: document, page_id: page.id)

      expect(result).to eq(Dry::Monads::Failure(:not_failed))
      expect(page.reload).to have_attributes(ocr_status: state.to_s, ocr_text: 'Umowa')
      expect(Archive::Workers::ExtractPageTextWorker.jobs).to be_empty
    end
  end

  it 'refuses a page of another document' do
    other = create(:archive_page)
    set_status(other, :failed)

    expect(operation.call(document: document, page_id: other.id)).to eq(Dry::Monads::Failure(:not_found))
    expect(other.reload.ocr_status).to eq('failed')
  end

  it 'refuses an unknown page' do
    expect(operation.call(document: document, page_id: 0)).to eq(Dry::Monads::Failure(:not_found))
  end

  it 'refuses a document in the trash' do
    set_status(page, :failed)
    document.update!(deleted_at: Time.current)

    expect(operation.call(document: document, page_id: page.id)).to eq(Dry::Monads::Failure(:trashed))
    expect(page.reload.ocr_status).to eq('failed')
  end
end
