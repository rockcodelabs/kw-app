# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'item factory' do
  it 'builds a not blocked item by default' do
    expect(create(:item)).not_to be_blocked
  end

  it 'keeps the item not blocked when a catalogue number is given' do
    item = create(:item, rentable_id: 20)

    expect(item.rentable_id).to eq(20)
    expect(item).not_to be_blocked
    expect(Db::Item.not_blocked).to include(item)
  end

  it 'still lets a spec block an item, with or without a catalogue number' do
    expect(create(:item, :blocked)).to be_blocked
    expect(create(:item, blocked: true, rentable_id: 21)).to be_blocked
  end

  it 'leaves the catalogue number empty by default' do
    expect(create(:item).rentable_id).to be_nil
  end
end
