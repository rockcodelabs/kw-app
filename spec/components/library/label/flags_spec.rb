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
      expect(described_class::CODES.size).to eq(43)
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

  describe 'assets' do
    it 'has a 128x96 1-bit PNG for every catalog country and no stray files' do
      countries.each do |country|
        path = described_class.asset_path(country)
        expect(path).to be_a(Pathname)
        expect(path).to exist, "missing asset for #{country}"

        data = File.binread(path)
        expect(data.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
        width, height, bit_depth, color_type = data.byteslice(16, 10).unpack('NNCC')
        expect([width, height, bit_depth, color_type]).to eq([128, 96, 1, 0]), "bad asset #{path.basename}"
        expect(data.bytesize).to be_between(50, 4096)
      end

      files = Dir[described_class::ASSET_DIR.join('*.png').to_s].map { |file| File.basename(file, '.png') }
      expect(files).to match_array(described_class::CODES.values)
    end

    it 'is neither blank nor entirely black for every flag' do
      countries.each do |country|
        mean = MiniMagick::Image.open(described_class.asset_path(country).to_s)['%[fx:mean]'].to_f
        expect(mean).to be_between(0.05, 0.95), "#{country} looks blank (mean #{mean})"
      end
    end
  end

  describe '.code' do
    it 'returns the uppercase ISO code' do
      expect(described_class.code('Polska')).to eq('PL')
      expect(described_class.code('Antarktyda')).to eq('AQ')
    end

    it 'returns a code for every catalog country' do
      expect(countries.map { |country| described_class.code(country) }).to all(match(/\A[A-Z]{2}\z/))
    end

    it 'returns nil for an unknown country' do
      expect(described_class.code('Atlantyda')).to be_nil
      expect(described_class.code(nil)).to be_nil
    end
  end

  describe '.asset_path' do
    it 'returns the committed PNG path' do
      expect(described_class.asset_path('Włochy').basename.to_s).to eq('it.png')
    end

    it 'returns nil for an unknown country' do
      expect(described_class.asset_path('Atlantyda')).to be_nil
    end
  end

  describe '.supported?' do
    it 'is true for catalog countries and false otherwise' do
      expect(countries.map { |country| described_class.supported?(country) }).to all(be(true))
      expect(described_class.supported?('Atlantyda')).to be(false)
      expect(described_class.supported?(nil)).to be(false)
    end
  end
end
