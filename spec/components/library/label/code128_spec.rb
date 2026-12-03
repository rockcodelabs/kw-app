# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Label::Code128 do
  # Expands a list of bar/space width strings (bar first) into 0/1 modules.
  def expand(*patterns)
    patterns.flat_map do |pattern|
      pattern.each_char.with_index.flat_map { |width, index| [index.even? ? 1 : 0] * width.to_i }
    end
  end

  describe 'PATTERNS' do
    it 'has 107 unique patterns (values 0..105 plus stop)' do
      expect(described_class::PATTERNS.size).to eq(107)
      expect(described_class::PATTERNS.uniq.size).to eq(107)
    end

    it 'uses 11 modules per symbol and 13 for the stop symbol' do
      described_class::PATTERNS.first(106).each { |pattern| expect(pattern.chars.sum(&:to_i)).to eq(11) }
      expect(described_class::PATTERNS[106]).to eq('2331112')
      expect(described_class::PATTERNS[106].chars.sum(&:to_i)).to eq(13)
    end

    it 'has the well known first and start symbols' do
      expect(described_class::PATTERNS[0]).to eq('212222')
      expect(described_class::PATTERNS[103]).to eq('211412')
      expect(described_class::PATTERNS[104]).to eq('211214')
      expect(described_class::PATTERNS[105]).to eq('211232')
    end
  end

  describe '.modules' do
    context 'with an even number of digits (Code Set C)' do
      subject(:modules) { described_class.modules('1234') }

      it 'encodes start C, 12, 34, checksum 82 and stop' do
        expect((105 + (1 * 12) + (2 * 34)) % 103).to eq(82)
        expect(modules).to eq(expand('211232', '112232', '131123', '121241', '2331112'))
      end

      it 'has 57 modules' do
        expect(modules.size).to eq(11 + (2 * 11) + 11 + 13)
      end

      it 'uses Code Set C values and checksum' do
        encoder = described_class.new('1234')
        expect(encoder.values).to eq([105, 12, 34])
        expect(encoder.checksum).to eq(82)
      end
    end

    context 'with text in Code Set B ("PJJ123C")' do
      subject(:modules) { described_class.modules('PJJ123C') }

      let(:encoder) { described_class.new('PJJ123C') }

      it 'uses start B and ASCII - 32 as values' do
        expect(encoder.values).to eq([104, 48, 42, 42, 17, 18, 19, 35])
      end

      # Wikipedia's example uses start A (103): 878 % 103 = 54; start B is one higher (879 % 103 = 55).
      it 'computes the checksum' do
        expect((104 + 48 + (2 * 42) + (3 * 42) + (4 * 17) + (5 * 18) + (6 * 19) + (7 * 35)) % 103).to eq(55)
        expect(encoder.checksum).to eq(55)
      end

      it 'encodes start, data, checksum and stop' do
        patterns = [104, 48, 42, 42, 17, 18, 19, 35, 55, 106].map { |value| described_class::PATTERNS[value] }
        expect(modules).to eq(expand(*patterns))
        expect(modules.size).to eq((9 * 11) + 13)
      end
    end

    it 'uses Code Set B for an odd number of digits' do
      encoder = described_class.new('123')
      expect(encoder.values).to eq([104, 17, 18, 19])
      expect(encoder.checksum).to eq((104 + 17 + (2 * 18) + (3 * 19)) % 103)
      expect(encoder.modules.size).to eq((5 * 11) + 13)
    end

    it 'uses Code Set C for a single pair of digits' do
      expect(described_class.new('00').values).to eq([105, 0])
      expect(described_class.modules('00').size).to eq((3 * 11) + 13)
    end

    it 'supports the whole printable ASCII range' do
      text = (32..126).map(&:chr).join
      expect(described_class.new(text).values.drop(1)).to eq((0..94).to_a)
      expect(described_class.modules(text).size).to eq((95 + 2) * 11 + 13)
    end

    it 'returns only 0/1 integers, starts with a bar and ends with the 2-module stop bar' do
      %w[1 12 123 1234 12345 abc].each do |text|
        modules = described_class.modules(text)
        expect(modules - [0, 1]).to be_empty
        expect(modules.first).to eq(1)
        expect(modules.last(3)).to eq([0, 1, 1])
      end
    end

    it 'raises ArgumentError for empty or unsupported text' do
      ['', 'zażółć', "tab\t", "new\nline", "\u007f", nil, 1234, :abc].each do |text|
        expect { described_class.modules(text) }.to raise_error(ArgumentError)
      end
    end
  end
end
