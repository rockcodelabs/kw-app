# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::UpdateRegion do
  subject(:operation) { described_class.new }

  let(:region) { create(:library_region, name: 'Bałkany', shelf_number: 4) }
  let(:guide) { create(:library_item, :guide) }

  it 'puts a guide on the shelf' do
    result = operation.call(item: guide, region_id: region.id)

    expect(result).to be_success
    expect(result.success).to eq(guide)
    expect(guide.reload.shelf).to eq(region)
  end

  it 'accepts the id as a String (a form value)' do
    expect(operation.call(item: guide, region_id: region.id.to_s)).to be_success

    expect(guide.reload.region_id).to eq(region.id)
  end

  it 'moves a guide to another shelf' do
    other = create(:library_region)
    guide.update_columns(region_id: other.id)

    expect(operation.call(item: guide, region_id: region.id)).to be_success

    expect(guide.reload.shelf).to eq(region)
  end

  it 'shows the new shelf at once on the same object (no stale association)' do
    guide.shelf # loads nil

    operation.call(item: guide, region_id: region.id)

    expect(guide.shelf).to eq(region)
  end

  it 'clears the shelf with a blank id' do
    guide.update_columns(region_id: region.id)

    expect(operation.call(item: guide, region_id: '')).to be_success
    expect(guide.reload.shelf).to be_nil

    guide.update_columns(region_id: region.id)
    expect(operation.call(item: guide, region_id: nil)).to be_success
    expect(guide.reload.shelf).to be_nil
  end

  it 'is idempotent' do
    operation.call(item: guide, region_id: region.id)

    expect { operation.call(item: guide, region_id: region.id) }.not_to(change { guide.reload.updated_at })
  end

  it 'rejects an unknown shelf and keeps the current one' do
    guide.update_columns(region_id: region.id)

    expect(operation.call(item: guide, region_id: 999_999)).to eq(Dry::Monads::Failure(:unknown_region))
    expect(operation.call(item: guide, region_id: 'abc')).to eq(Dry::Monads::Failure(:unknown_region))
    expect(guide.reload.shelf).to eq(region)
  end

  it 'refuses items that are not guides' do
    book = create(:library_item, :book)
    magazine = create(:library_item, :magazine)

    expect(operation.call(item: book, region_id: region.id)).to eq(Dry::Monads::Failure(:not_a_guide))
    expect(operation.call(item: magazine, region_id: region.id)).to eq(Dry::Monads::Failure(:not_a_guide))
    expect(book.reload.shelf).to be_nil
  end

  it 'saves a legacy guide that no longer passes the catalog validations' do
    guide.update_columns(countries: %w[Atlantyda])

    expect(operation.call(item: guide, region_id: region.id)).to be_success

    expect(guide.reload.shelf).to eq(region)
  end

  it 'does not touch the countries of the book (the shelf only suggests them)' do
    region.update!(countries: %w[Serbia Albania])
    guide.update_columns(countries: %w[Polska])

    operation.call(item: guide, region_id: region.id)

    expect(guide.reload.countries).to eq(%w[Polska])
  end
end
