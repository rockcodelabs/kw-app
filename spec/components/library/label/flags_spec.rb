# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Label::Flags do
  let(:countries) { Library::Catalog::COUNTRIES }

  describe 'CODES' do
    it 'is frozen' do
      expect(described_class::CODES).to be_frozen
    end

    it 'covers exactly the catalog countries, no extras' do
      expect(described_class::CODES.keys).to match_array(countries)
      expect(described_class::CODES.size).to eq(49)
    end

    it 'has the countries added for the regions (shelves)' do
      expect(described_class::CODES.slice('Serbia', 'Bośnia i Hercegowina', 'Cypr', 'Malta', 'Dania', 'Finlandia'))
        .to eq('Serbia' => 'rs', 'Bośnia i Hercegowina' => 'ba', 'Cypr' => 'cy', 'Malta' => 'mt', 'Dania' => 'dk', 'Finlandia' => 'fi')
    end

    it 'uses unique lowercase two-letter ISO codes' do
      codes = described_class::CODES.values
      expect(codes).to all(match(/\A[a-z]{2}\z/))
      expect(codes.uniq.size).to eq(codes.size)
    end

    it 'maps a few well-known countries' do
      expect(described_class::CODES.slice('Polska', 'Włochy', 'Francja', 'USA', 'Antarktyda'))
        .to eq('Polska' => 'pl', 'Włochy' => 'it', 'Francja' => 'fr', 'USA' => 'us', 'Antarktyda' => 'aq')
    end
  end

  describe '.code' do
    it 'returns the uppercase ISO code' do
      expect(described_class.code('Polska')).to eq('PL')
      expect(described_class.code('Antarktyda')).to eq('AQ')
    end

    it 'returns a unique two-letter uppercase code for every catalog country' do
      codes = countries.map { |country| described_class.code(country) }
      expect(codes).to all(match(/\A[A-Z]{2}\z/))
      expect(codes.uniq.size).to eq(countries.size)
    end

    it 'returns nil for an unknown country' do
      expect(described_class.code('Atlantyda')).to be_nil
      expect(described_class.code(nil)).to be_nil
    end
  end

  describe '.supported?' do
    it 'is true for catalog countries and false otherwise' do
      expect(countries.map { |country| described_class.supported?(country) }).to all(be(true))
      expect(described_class.supported?('Atlantyda')).to be(false)
      expect(described_class.supported?('polska')).to be(false)
      expect(described_class.supported?(nil)).to be(false)
    end
  end

  describe 'public API' do
    it 'has no asset or path API any more' do
      expect(described_class.constants).to match_array([:CODES])
      expect(described_class.singleton_methods.sort).to eq(%i[code supported?])
    end
  end
end
