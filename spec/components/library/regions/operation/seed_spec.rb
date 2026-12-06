# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Regions::Operation::Seed do
  subject(:operation) { described_class.new }

  def shelf(name)
    Library::RegionRecord.find_by!(name: name)
  end

  describe 'SHELVES' do
    let(:shelves) { described_class::SHELVES }

    it 'are the 11 shelves of the library, numbered 1 to 11 with unique names' do
      expect(shelves.map(&:first)).to eq((1..11).to_a)
      expect(shelves.map { |_, name, _| name }.uniq.size).to eq(11)
      expect(shelves.last.second).to eq('Różne')
      expect(shelves.last.third).to eq([])
    end

    it 'use only catalog countries and never the same country on two shelves' do
      countries = shelves.flat_map(&:third)

      expect(countries - Library::Catalog::COUNTRIES).to eq([])
      expect(countries.uniq.size).to eq(countries.size)
    end

    it 'are frozen' do
      expect(shelves).to be_frozen
    end
  end

  describe 'dry run (the default)' do
    it 'reports what it would create and writes nothing' do
      result = operation.call

      expect(result).to be_success
      stats = result.success
      expect(stats).to include(applied: false, created: 11, completed: 0, unchanged: 0, conflicts: 0)
      expect(stats[:shelves].map { |row| row[:action] }.uniq).to eq([:create])
      expect(stats[:shelves].find { |row| row[:name] == 'Bałkany' }[:add])
        .to eq(['Serbia', 'Bośnia i Hercegowina', 'Albania', 'Rumunia', 'Chorwacja', 'Bułgaria'].sort_by { |c| Library::Catalog::COUNTRIES.index(c) })
      expect(Library::RegionRecord.count).to eq(0)
      expect(Library::RegionCountryRecord.count).to eq(0)
    end
  end

  describe 'apply' do
    it 'creates the 11 shelves with their countries' do
      result = operation.call(apply: true)

      expect(result).to be_success
      expect(result.success).to include(applied: true, created: 11)
      expect(Library::RegionRecord.ordered.map(&:shelf_number)).to eq((1..11).to_a)
      expect(shelf('Polska').countries).to eq(%w[Polska])
      expect(shelf('Słowacja i Czechy').countries).to match_array(%w[Słowacja Czechy])
      expect(shelf('Bałkany').countries).to match_array(['Serbia', 'Bośnia i Hercegowina', 'Rumunia', 'Chorwacja', 'Bułgaria', 'Albania'])
      expect(shelf('Różne').countries).to eq([])
      expect(shelf('Różne').shelf_number).to eq(11)
    end

    it 'leaves the catalog countries that no shelf takes without a shelf' do
      operation.call(apply: true)

      taken = Library::RegionCountryRecord.pluck(:country)
      expect(Library::Catalog::COUNTRIES - taken).to match_array(%w[Słowenia Czarnogóra Ukraina Gruzja Islandia Antarktyda])
    end

    it 'is idempotent: a second run changes nothing' do
      operation.call(apply: true)
      before = Library::RegionRecord.order(:id).pluck(:id, :updated_at)

      result = operation.call(apply: true)

      expect(result.success).to include(created: 0, completed: 0, unchanged: 11, conflicts: 0)
      expect(Library::RegionRecord.order(:id).pluck(:id, :updated_at)).to eq(before)
      expect(Library::RegionCountryRecord.count).to eq(Library::Catalog::COUNTRIES.size - 6)
    end

    it 'completes an existing shelf (found by name, ignoring case) without removing or renaming anything' do
      balkans = create(:library_region, name: 'bałkany', shelf_number: 40, countries: %w[Serbia Ukraina])

      result = operation.call(apply: true)

      expect(result.success).to include(created: 10, completed: 1)
      balkans.reload
      expect(balkans.name).to eq('bałkany')
      expect(balkans.shelf_number).to eq(40)
      expect(balkans.countries).to match_array(['Serbia', 'Ukraina', 'Bośnia i Hercegowina', 'Rumunia', 'Chorwacja', 'Bułgaria', 'Albania'])
      expect(Library::RegionRecord.where('LOWER(name) = ?', 'bałkany').count).to eq(1)
    end

    it 'does not move a country that sits on another shelf, and says where it is' do
      other = create(:library_region, name: 'Moja półka', shelf_number: 50, countries: %w[Albania])

      result = operation.call(apply: true)

      expect(other.reload.countries).to eq(%w[Albania])
      expect(shelf('Bałkany').countries).not_to include('Albania')
      row = result.success[:shelves].find { |entry| entry[:name] == 'Bałkany' }
      expect(row[:skipped]).to eq('Albania' => 'Moja półka')
    end

    it 'skips a shelf whose number is used by a shelf with another name, and still creates the others' do
      create(:library_region, name: 'Cudza półka', shelf_number: 2)

      result = operation.call(apply: true)

      expect(result.success).to include(created: 10, conflicts: 1)
      row = result.success[:shelves].find { |entry| entry[:name] == 'Polska' }
      expect(row).to include(action: :conflict, clash_with: 'Cudza półka')
      expect(Library::RegionRecord.find_by(name: 'Polska')).to be_nil
      expect(Library::RegionRecord.find_by(name: 'Cudza półka')).to be_present
    end

    it 'is all or nothing when a write fails' do
      calls = 0
      allow(Library::RegionRecord).to receive(:create!).and_wrap_original do |original, *args, **kwargs|
        calls += 1
        raise ActiveRecord::RecordInvalid, Library::RegionRecord.new if calls == 4

        original.call(*args, **kwargs)
      end

      result = operation.call(apply: true)

      expect(result).to be_failure
      expect(result.failure).to include(:error, :message)
      expect(Library::RegionRecord.count).to eq(0)
      expect(Library::RegionCountryRecord.count).to eq(0)
    end

    it 'does not touch books' do
      guide = create(:library_item, :guide, countries: %w[Serbia])

      operation.call(apply: true)

      expect(guide.reload.region_id).to be_nil
      expect(guide.countries).to eq(%w[Serbia])
    end
  end
end
