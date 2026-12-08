# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::CountryRecord do
  it 'normalizes the name and upcases the code' do
    record = described_class.create!(name: '  Wyspy   Owcze ', code: 'fo')

    expect(record).to have_attributes(name: 'Wyspy Owcze', code: 'FO')
  end

  it 'rejects a code that is not two letters' do
    expect(described_class.new(name: 'Coś', code: 'ISL')).not_to be_valid
    expect(described_class.new(name: 'Coś', code: '1A')).not_to be_valid
  end

  it 'rejects a name or code of a built-in country, ignoring case' do
    expect(described_class.new(name: 'polska', code: 'ZZ')).not_to be_valid
    expect(described_class.new(name: 'Nowy', code: 'pl')).not_to be_valid
  end

  it 'rejects a duplicate name or code' do
    described_class.create!(name: 'Wyspy Owcze', code: 'FO')

    expect(described_class.new(name: 'WYSPY OWCZE', code: 'XX')).not_to be_valid
    expect(described_class.new(name: 'Inne', code: 'fo')).not_to be_valid
  end

  it 'rejects commas and semicolons in the name' do
    expect(described_class.new(name: 'A, B', code: 'ZZ')).not_to be_valid
  end

  describe 'in the catalog' do
    before { described_class.create!(name: 'Wyspy Owcze', code: 'FO') }

    it 'extends the country list after the built-in ones' do
      expect(Library::Catalog.countries).to eq(Library::Catalog::COUNTRIES + ['Wyspy Owcze'])
    end

    it 'gives the new country a flag code' do
      expect(Library::Label::Flags.code('Wyspy Owcze')).to eq('FO')
      expect(Library::Label::Flags.supported?('Wyspy Owcze')).to be(true)
      expect(Library::Label::Flags.supported?('Atlantyda')).to be(false)
    end

    it 'lets a book have the country and rejects an unknown one' do
      expect(build(:library_item, countries: ['Wyspy Owcze'])).to be_valid
      expect(build(:library_item, countries: ['Atlantyda'])).not_to be_valid
    end

    it 'renders the country label image' do
      expect(Library::Label::FlagImage.new(country: 'Wyspy Owcze').png).to start_with("\x89PNG".b)
    end
  end
end
