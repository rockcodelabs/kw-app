# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::RemovePage do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }
  let!(:first) { create(:archive_page, document: document, position: 1) }
  let!(:second) { create(:archive_page, document: document, position: 2) }
  let!(:third) { create(:archive_page, document: document, position: 3) }

  it 'removes the page and its stored files' do
    path = second.reload.file.path
    thumb = second.file.thumb.path
    expect(File).to exist(path)

    result = operation.call(document: document, page_id: second.id)

    expect(result).to be_success
    expect(result.value!).to eq(second)
    expect(Archive::PageRecord.exists?(second.id)).to be(false)
    expect(File).not_to exist(path)
    expect(File).not_to exist(thumb)
  end

  it 'closes the gap in the page numbers' do
    operation.call(document: document, page_id: first.id)

    expect(document.reload.pages.map(&:id)).to eq([second.id, third.id])
    expect(document.pages.map(&:position)).to eq([1, 2])
  end

  it 'leaves the other pages and their files alone' do
    operation.call(document: document, page_id: second.id)

    expect(File).to exist(first.reload.file.path)
    expect(File).to exist(third.reload.file.path)
  end

  it 'can remove the only page' do
    operation.call(document: document, page_id: first.id)
    operation.call(document: document, page_id: second.id)

    expect(operation.call(document: document, page_id: third.id)).to be_success
    expect(document.reload.pages).to be_empty
  end

  it 'accepts the id as a string (from the URL)' do
    expect(operation.call(document: document, page_id: second.id.to_s)).to be_success
  end

  it 'does not find a page that does not exist' do
    expect(operation.call(document: document, page_id: 0)).to eq(Dry::Monads::Failure(:not_found))
  end

  it 'does not remove a page of another document' do
    foreign = create(:archive_page)

    expect(operation.call(document: document, page_id: foreign.id)).to eq(Dry::Monads::Failure(:not_found))
    expect(Archive::PageRecord.exists?(foreign.id)).to be(true)
  end

  it 'refuses a trashed document' do
    document.update!(deleted_at: Time.current)

    expect(operation.call(document: document, page_id: first.id)).to eq(Dry::Monads::Failure(:trashed))
    expect(Archive::PageRecord.exists?(first.id)).to be(true)
  end
end
