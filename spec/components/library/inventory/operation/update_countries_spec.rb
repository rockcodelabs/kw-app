# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::UpdateCountries do
  subject(:operation) { described_class.new }

  let(:item) { create(:library_item) }

  it 'adds a catalog country given as a String' do
    result = operation.call(item: item, add: 'Słowacja')

    expect(result).to be_success
    expect(result.success).to eq(item)
    expect(item.reload.countries).to eq(['Słowacja'])
  end

  it 'adds several countries given as an Array, ignoring blanks and duplicates' do
    item.update_columns(countries: ['Polska'])

    expect(operation.call(item: item, add: ['', 'Słowacja', 'Czechy', 'Słowacja', 'Polska'])).to be_success

    expect(item.reload.countries).to eq(%w[Polska Słowacja Czechy])
  end

  it 'is idempotent and never duplicates a country' do
    item.update_columns(countries: ['Polska'])

    2.times { expect(operation.call(item: item, add: 'Polska')).to be_success }

    expect(item.reload.countries).to eq(['Polska'])
  end

  it 'does not write anything when nothing changes' do
    item.update_columns(countries: ['Polska'], updated_at: 1.day.ago)

    expect { operation.call(item: item, add: 'Polska', remove: 'Czechy') }.not_to(change { item.reload.updated_at })
  end

  it 'treats blank values and an Array of blanks as nothing chosen' do
    expect(operation.call(item: item, add: [''], remove: [''])).to be_success
    expect(operation.call(item: item, add: '')).to be_success
    expect(operation.call(item: item)).to be_success
    expect(item.reload.countries).to eq([])
  end

  it 'removes the given countries and ignores the ones the book does not have' do
    item.update_columns(countries: %w[Polska Słowacja Czechy])

    expect(operation.call(item: item, remove: %w[Słowacja Nepal])).to be_success

    expect(item.reload.countries).to eq(%w[Polska Czechy])
  end

  it 'removes a name that is not in the catalog (legacy data)' do
    item.update_columns(countries: %w[Polska Atlantyda])

    expect(operation.call(item: item, remove: 'Atlantyda')).to be_success

    expect(item.reload.countries).to eq(['Polska'])
  end

  it 'adds and removes in one call' do
    item.update_columns(countries: %w[Polska Słowacja])

    operation.call(item: item, add: 'Czechy', remove: 'Polska')

    expect(item.reload.countries).to eq(%w[Słowacja Czechy])
  end

  it 'rejects an unknown country without writing anything, even when others are valid' do
    item.update_columns(countries: ['Polska'])

    result = operation.call(item: item, add: %w[Słowacja Atlantyda], remove: 'Polska')

    expect(result.failure).to eq(:invalid_country)
    expect(item.reload.countries).to eq(['Polska'])
  end

  it 'touches updated_at when it changes the countries' do
    item.update_columns(updated_at: 1.day.ago)

    operation.call(item: item, add: 'Nepal')

    expect(item.reload.updated_at).to be_within(1.minute).of(Time.current)
  end

  it 'saves legacy items whose catalog data would fail validation' do
    item.update_columns(countries: ['Atlantyda'], disciplines: ['Nieznana'])

    expect(operation.call(item: item, add: 'Polska')).to be_success
    expect(item.reload.countries).to eq(%w[Atlantyda Polska])
  end
end
