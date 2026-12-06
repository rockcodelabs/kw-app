# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::RegionRecord do
  describe 'validations' do
    it 'is valid with a name and a shelf number' do
      expect(build(:library_region, name: 'Bałkany', shelf_number: 4)).to be_valid
    end

    it 'needs a name' do
      region = build(:library_region, name: ' ')

      expect(region).not_to be_valid
      expect(region.errors[:name]).to be_present
    end

    it 'needs a unique name, ignoring case' do
      create(:library_region, name: 'Polska')
      region = build(:library_region, name: 'polska')

      expect(region).not_to be_valid
      expect(region.errors[:name]).to be_present
    end

    it 'needs a shelf number that is a positive whole number' do
      expect(build(:library_region, shelf_number: nil)).not_to be_valid
      expect(build(:library_region, shelf_number: 0)).not_to be_valid
      expect(build(:library_region, shelf_number: -1)).not_to be_valid
      expect(build(:library_region, shelf_number: 1.5)).not_to be_valid
    end

    it 'needs a unique shelf number' do
      create(:library_region, shelf_number: 4)
      region = build(:library_region, shelf_number: 4)

      expect(region).not_to be_valid
      expect(region.errors[:shelf_number]).to be_present
    end
  end

  describe 'countries' do
    it 'are saved with the region and read back in catalog order' do
      region = create(:library_region, countries: %w[Serbia Albania])

      expect(described_class.find(region.id).countries).to eq(%w[Serbia Albania])
    end

    it 'drop blank values and duplicates' do
      region = create(:library_region, countries: ['', 'Polska', 'Polska', nil])

      expect(region.reload.countries).to eq(%w[Polska])
    end

    it 'can be replaced: removed ones are deleted, new ones added' do
      region = create(:library_region, countries: %w[Serbia Albania])

      region.update!(countries: %w[Albania Bułgaria])

      expect(region.reload.countries).to match_array(%w[Albania Bułgaria])
      expect(Library::RegionCountryRecord.where(region_id: region.id).count).to eq(2)
    end

    it 'can be emptied (the shelf Różne has none)' do
      region = create(:library_region, countries: %w[Serbia])

      region.update!(countries: [])

      expect(region.reload.countries).to eq([])
    end

    it 'must be catalog countries' do
      region = build(:library_region, countries: %w[Polska Atlantyda])

      expect(region).not_to be_valid
      expect(region.errors[:countries]).to include('zawiera nieznane kraje: Atlantyda')
    end

    it 'cannot belong to another region, and the message names that region' do
      create(:library_region, name: 'Bałkany', countries: %w[Serbia])
      region = build(:library_region, name: 'Inne', countries: %w[Serbia Albania])

      expect(region).not_to be_valid
      expect(region.errors[:countries]).to eq(['Kraj Serbia jest już w regionie Bałkany'])
    end

    it 'may stay in the region that already has them when it is edited' do
      region = create(:library_region, countries: %w[Serbia])

      expect(region.update(name: 'Nowa nazwa')).to be(true)
    end

    it 'cannot be saved twice in different regions even when validation is skipped (database rule)' do
      create(:library_region, countries: %w[Serbia])
      other = build(:library_region, countries: %w[Serbia])

      expect { other.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe '.ordered' do
    it 'sorts by shelf number' do
      second = create(:library_region, shelf_number: 20)
      first = create(:library_region, shelf_number: 3)
      third = create(:library_region, shelf_number: 150)

      expect(described_class.ordered).to eq([first, second, third])
    end
  end

  describe '#label' do
    it 'shows the shelf number and the name' do
      expect(build(:library_region, name: 'Bałkany', shelf_number: 4).label).to eq('Półka 4 · Bałkany')
    end
  end

  describe 'items' do
    it 'cannot be destroyed while a book is on the shelf' do
      region = create(:library_region)
      create(:library_item, :guide, shelf: region)

      expect(region.destroy).to be(false)
      expect(described_class.exists?(region.id)).to be(true)
    end

    it 'is destroyed with its countries when it has no books' do
      region = create(:library_region, countries: %w[Serbia])

      expect { region.destroy }.to change(described_class, :count).by(-1)
                                     .and change(Library::RegionCountryRecord, :count).by(-1)
    end
  end
end
