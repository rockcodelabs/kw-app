# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::CountryFlag do
  describe '.emoji' do
    it 'builds the flag emoji from the ISO code of a catalog country' do
      expect(described_class.emoji('Polska')).to eq("\u{1F1F5}\u{1F1F1}")
      expect(described_class.emoji('Antarktyda')).to eq("\u{1F1E6}\u{1F1F6}")
    end

    it 'has an emoji for every catalog country' do
      emojis = Library::Catalog::COUNTRIES.map { |country| described_class.emoji(country) }

      expect(emojis).to all(match(/\A[\u{1F1E6}-\u{1F1FF}]{2}\z/))
    end

    it 'is nil for a name outside the catalog' do
      expect(described_class.emoji('Atlantyda')).to be_nil
      expect(described_class.emoji(nil)).to be_nil
    end
  end

  describe '.option_label' do
    it 'shows the flag, the name and the number of books' do
      expect(described_class.option_label('Polska', 12)).to eq("\u{1F1F5}\u{1F1F1} Polska (12)")
    end

    it 'shows just the name and count when there is no flag' do
      expect(described_class.option_label('Atlantyda', 1)).to eq('Atlantyda (1)')
    end
  end
end
