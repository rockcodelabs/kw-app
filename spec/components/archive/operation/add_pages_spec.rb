# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::AddPages do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }

  it 'adds the photos after the existing pages' do
    create(:archive_page, document: document, position: 1)
    create(:archive_page, document: document, position: 2)

    result = operation.call(document: document, files: [image_upload, image_upload])

    expect(result).to be_success
    expect(result.value!.map(&:position)).to eq([3, 4])
    expect(document.reload.pages.map(&:position)).to eq([1, 2, 3, 4])
  end

  it 'starts at 1 for a document without pages' do
    expect(operation.call(document: document, files: [image_upload]).value!.map(&:position)).to eq([1])
  end

  it 'continues after the highest position even when a page was removed earlier' do
    create(:archive_page, document: document, position: 1)
    create(:archive_page, document: document, position: 5)

    expect(operation.call(document: document, files: [image_upload]).value!.map(&:position)).to eq([6])
  end

  it 'ignores empty file fields' do
    expect(operation.call(document: document, files: ['', image_upload]).value!.size).to eq(1)
  end

  it 'fails without any file' do
    expect(operation.call(document: document, files: [])).to eq(Dry::Monads::Failure(:no_files))
    expect(operation.call(document: document, files: nil)).to eq(Dry::Monads::Failure(:no_files))
  end

  describe 'the 20 page limit' do
    before { create_list(:archive_page, 19, document: document) }

    it 'accepts the 20th page' do
      expect(operation.call(document: document, files: [image_upload])).to be_success
      expect(document.pages.count).to eq(20)
    end

    it 'refuses a batch that does not fit, adds none of it and says how many fit' do
      result = operation.call(document: document, files: [image_upload, image_upload])

      expect(result).to eq(Dry::Monads::Failure([:too_many_pages, 1]))
      expect(document.pages.count).to eq(19)
    end

    it 'says that nothing fits on a full document' do
      create(:archive_page, document: document)

      expect(operation.call(document: document, files: [image_upload]))
        .to eq(Dry::Monads::Failure([:too_many_pages, 0]))
    end
  end

  it 'adds nothing when one file is not allowed' do
    result = operation.call(document: document, files: [image_upload, svg_upload])

    expect(result).to be_failure
    expect(result.failure.first).to eq(:invalid_file)
    expect(document.pages.count).to eq(0)
    expect(stored_page_files).to be_empty
  end

  it 'keeps the existing pages when a new file is not allowed' do
    create(:archive_page, document: document, position: 1)

    operation.call(document: document, files: [svg_upload])

    expect(document.reload.pages.count).to eq(1)
  end

  it 'refuses a trashed document' do
    trashed = create(:archive_document, :trashed)

    expect(operation.call(document: trashed, files: [image_upload])).to eq(Dry::Monads::Failure(:trashed))
    expect(trashed.pages.count).to eq(0)
  end
end
