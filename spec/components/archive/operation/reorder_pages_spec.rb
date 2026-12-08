# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::ReorderPages do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }
  let!(:first) { create(:archive_page, document: document, position: 1) }
  let!(:second) { create(:archive_page, document: document, position: 2) }
  let!(:third) { create(:archive_page, document: document, position: 3) }

  def order
    document.reload.pages.map(&:id)
  end

  it 'moves a page up' do
    result = operation.call(document: document, page_id: second.id, direction: 'up')

    expect(result).to be_success
    expect(result.value!.map(&:id)).to eq([second.id, first.id, third.id])
    expect(order).to eq([second.id, first.id, third.id])
  end

  it 'moves a page down' do
    operation.call(document: document, page_id: second.id, direction: 'down')

    expect(order).to eq([first.id, third.id, second.id])
  end

  it 'accepts symbols and string ids' do
    operation.call(document: document, page_id: third.id.to_s, direction: :up)

    expect(order).to eq([first.id, third.id, second.id])
  end

  it 'keeps the first page first when asked to move it up' do
    expect(operation.call(document: document, page_id: first.id, direction: 'up')).to be_success
    expect(order).to eq([first.id, second.id, third.id])
  end

  it 'keeps the last page last when asked to move it down' do
    expect(operation.call(document: document, page_id: third.id, direction: 'down')).to be_success
    expect(order).to eq([first.id, second.id, third.id])
  end

  it 'renumbers the pages 1..n, also when the positions had gaps or duplicates' do
    first.update_columns(position: 4)
    second.update_columns(position: 4)
    third.update_columns(position: 9)

    operation.call(document: document, page_id: third.id, direction: 'up')

    expect(document.reload.pages.map(&:position)).to eq([1, 2, 3])
  end

  it 'does not touch the stored files' do
    path = second.reload.file.path

    operation.call(document: document, page_id: second.id, direction: 'up')

    expect(File).to exist(path)
    expect(second.reload.file.path).to eq(path)
  end

  it 'rejects an unknown direction' do
    expect(operation.call(document: document, page_id: first.id, direction: 'left'))
      .to eq(Dry::Monads::Failure(:invalid_direction))
    expect(operation.call(document: document, page_id: first.id, direction: nil))
      .to eq(Dry::Monads::Failure(:invalid_direction))
  end

  it 'does not find a page that does not exist or belongs to another document' do
    foreign = create(:archive_page)

    expect(operation.call(document: document, page_id: 0, direction: 'up')).to eq(Dry::Monads::Failure(:not_found))
    expect(operation.call(document: document, page_id: foreign.id, direction: 'up')).to eq(Dry::Monads::Failure(:not_found))
  end

  it 'refuses a trashed document' do
    document.update!(deleted_at: Time.current)

    expect(operation.call(document: document, page_id: second.id, direction: 'up')).to eq(Dry::Monads::Failure(:trashed))
    expect(order).to eq([first.id, second.id, third.id])
  end
end
