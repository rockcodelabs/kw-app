# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::PublicationYear do
  let(:item) { build(:library_item) }

  describe '.date' do
    it 'turns a year into the first day of that year' do
      result = described_class.date(item, '1998')

      expect(result).to be_success
      expect(result.success).to eq(Date.new(1998))
    end

    it 'accepts an Integer and surrounding spaces' do
      expect(described_class.date(item, 2005).success).to eq(Date.new(2005))
      expect(described_class.date(item, ' 1987 ').success).to eq(Date.new(1987))
    end

    it 'is Success(nil) for a blank value (clears the year)' do
      expect(described_class.date(item, '')).to be_success
      expect(described_class.date(item, nil).success).to be_nil
    end

    it 'keeps the stored date when it already has that year' do
      item.publishment_at = Date.new(1998, 6, 15)

      expect(described_class.date(item, '1998').success).to eq(Date.new(1998, 6, 15))
    end

    it 'rejects text, decimals and years outside 1..9999' do
      %w[abc 19.5 0 10000 -5 1e3].each do |input|
        result = described_class.date(item, input)

        expect(result).to be_failure, "expected #{input.inspect} to be rejected"
        expect(result.failure).to eq(['Wpisz prawidłowy rok wydania.'])
      end
    end
  end
end
