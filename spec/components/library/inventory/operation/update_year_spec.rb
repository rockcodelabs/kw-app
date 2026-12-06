# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::UpdateYear do
  subject(:operation) { described_class.new }

  let(:item) { create(:library_item, publishment_at: nil) }

  it 'saves the year as the first day of that year' do
    result = operation.call(item: item, year: '1998')

    expect(result).to be_success
    expect(result.success).to eq(item)
    expect(item.reload.publishment_at).to eq(Date.new(1998))
  end

  it 'overwrites an existing year' do
    item.update_columns(publishment_at: Date.new(1990))

    expect(operation.call(item: item, year: '2001')).to be_success

    expect(item.reload.publishment_at).to eq(Date.new(2001))
  end

  it 'keeps the stored date when it already has that year' do
    item.update_columns(publishment_at: Date.new(1998, 6, 15))

    expect(operation.call(item: item, year: '1998')).to be_success

    expect(item.reload.publishment_at).to eq(Date.new(1998, 6, 15))
  end

  it 'rejects a blank year and does not clear an existing one' do
    item.update_columns(publishment_at: Date.new(1990))

    expect(operation.call(item: item, year: ' ')).to eq(Dry::Monads::Failure(:invalid_year))
    expect(operation.call(item: item, year: nil)).to eq(Dry::Monads::Failure(:invalid_year))
    expect(item.reload.publishment_at).to eq(Date.new(1990))
  end

  it 'rejects text and years outside 1..9999, writing nothing' do
    %w[abc 19.5 0 10000].each do |input|
      expect(operation.call(item: item, year: input)).to eq(Dry::Monads::Failure(:invalid_year))
    end
    expect(item.reload.publishment_at).to be_nil
  end

  it 'saves a legacy item that no longer passes the catalog validations' do
    item.update_columns(countries: %w[Atlantyda])

    expect(operation.call(item: item, year: '1998')).to be_success

    expect(item.reload.publishment_at).to eq(Date.new(1998))
  end
end
