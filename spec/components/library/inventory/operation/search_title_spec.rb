# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::SearchTitle do
  subject(:operation) { described_class.new }

  it 'finds numbered items by a partial title regardless of case' do
    item = create(:library_item, title: 'Tatry Wysokie. Przewodnik', item_id: 12)
    create(:library_item, title: 'Alpy', item_id: 13)

    expect(operation.call(query: 'tatry wys').success).to eq([item])
  end

  it 'matches the original title and author names' do
    original = create(:library_item, title: 'Dolomity', original_title: 'Dolomiti Classic', item_id: 21)
    by_author = create(:library_item, title: 'Zupełnie inny', item_id: 22)
    by_author.authors << create(:library_author, name: 'Jan Kowalski')

    expect(operation.call(query: 'classic').success).to eq([original])
    expect(operation.call(query: 'kowalski').success).to eq([by_author])
  end

  it 'leaves out items that have no library number' do
    create(:library_item, title: 'Bez numeru', item_id: nil)

    expect(operation.call(query: 'Bez numeru').success).to eq([])
  end

  it 'treats percent and underscore as plain characters' do
    create(:library_item, title: 'Tatry', item_id: 31)

    expect(operation.call(query: '%%').success).to eq([])
  end

  it 'rejects a query shorter than two characters' do
    expect(operation.call(query: ' a ').failure).to eq(:too_short)
  end

  it 'returns at most ten results ordered by title' do
    12.times { |index| create(:library_item, title: "Przewodnik #{format('%02d', index)}", item_id: 100 + index) }

    titles = operation.call(query: 'Przewodnik').success.map(&:title)

    expect(titles.size).to eq(10)
    expect(titles).to eq(titles.sort)
  end
end
