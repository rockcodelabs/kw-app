# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Regions::Operation::Save do
  subject(:operation) { described_class.new }

  let(:attributes) { { name: 'Bałkany', shelf_number: '4', countries: ['', 'Serbia', 'Albania'] } }

  describe 'creating' do
    it 'creates the region with its countries' do
      result = operation.call(attributes: attributes)

      expect(result).to be_success
      region = result.success
      expect(region).to be_persisted
      expect(region.name).to eq('Bałkany')
      expect(region.shelf_number).to eq(4)
      expect(region.reload.countries).to eq(%w[Serbia Albania])
    end

    it 'creates a region with no countries (the shelf Różne)' do
      result = operation.call(attributes: { name: 'Różne', shelf_number: '11' })

      expect(result).to be_success
      expect(result.success.countries).to eq([])
    end

    it 'returns the invalid region with its errors and writes nothing' do
      result = operation.call(attributes: attributes.merge(name: ' '))

      expect(result).to be_failure
      kind, region = result.failure
      expect(kind).to eq(:invalid)
      expect(region).not_to be_persisted
      expect(region.errors[:name]).to be_present
      expect(Library::RegionRecord.count).to eq(0)
      expect(Library::RegionCountryRecord.count).to eq(0)
    end

    it 'rejects a country that is already in another region and names that region' do
      create(:library_region, name: 'Włochy i spółka', countries: %w[Albania])

      result = operation.call(attributes: attributes)

      expect(result).to be_failure
      expect(result.failure.last.errors[:countries]).to eq(['Kraj Albania jest już w regionie Włochy i spółka'])
      expect(Library::RegionRecord.pluck(:name)).to eq(['Włochy i spółka'])
    end

    it 'ignores attributes it does not know' do
      result = operation.call(attributes: attributes.merge(id: 1, created_at: 1.year.ago))

      expect(result).to be_success
      expect(result.success.id).not_to eq(1)
    end
  end

  describe 'updating' do
    let!(:region) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania]) }

    it 'changes the name, the shelf number and the countries' do
      result = operation.call(region: region, attributes: { name: 'Bałkany Zachodnie', shelf_number: '5', countries: %w[Albania Chorwacja] })

      expect(result).to be_success
      region.reload
      expect(region.name).to eq('Bałkany Zachodnie')
      expect(region.shelf_number).to eq(5)
      expect(region.countries).to match_array(%w[Albania Chorwacja])
    end

    it 'leaves the countries alone when the key is missing' do
      expect(operation.call(region: region, attributes: { name: 'Nowa nazwa' })).to be_success

      expect(region.reload.countries).to eq(%w[Serbia Albania])
    end

    it 'empties the countries with an empty list' do
      expect(operation.call(region: region, attributes: { countries: [''] })).to be_success

      expect(region.reload.countries).to eq([])
    end

    it 'keeps the stored region untouched when the new data is invalid' do
      create(:library_region, name: 'Inny', shelf_number: 9)

      result = operation.call(region: region, attributes: { shelf_number: '9', countries: %w[Polska] })

      expect(result).to be_failure
      expect(result.failure.last.errors[:shelf_number]).to be_present
      region.reload
      expect(region.shelf_number).to eq(4)
      expect(region.countries).to eq(%w[Serbia Albania])
    end

    it 'lets the region keep its own countries and take a country another region just gave up' do
      other = create(:library_region, countries: %w[Polska])
      expect(operation.call(region: other, attributes: { countries: [] })).to be_success

      result = operation.call(region: region, attributes: { countries: %w[Serbia Polska] })

      expect(result).to be_success
      expect(region.reload.countries).to match_array(%w[Serbia Polska])
    end
  end

  describe 'a race on the unique indexes' do
    it 'turns the database error into an invalid region instead of raising' do
      allow_any_instance_of(Library::RegionRecord).to receive(:save).and_raise(ActiveRecord::RecordNotUnique) # rubocop:disable RSpec/AnyInstance

      result = operation.call(attributes: attributes)

      expect(result).to be_failure
      kind, region = result.failure
      expect(kind).to eq(:invalid)
      expect(region.errors[:base]).to be_present
    end
  end
end
