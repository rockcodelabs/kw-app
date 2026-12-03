# frozen_string_literal: true

require 'rails_helper'
require_relative 'label_pixels_helper'

RSpec.describe Library::Label::FlagImage do
  include LabelPixelsHelper

  let(:png_signature) { "\x89PNG\r\n\x1A\n".b }

  def landscape_pixels(country)
    decode(described_class.new(country: country).png, 320, 96)
  end

  describe 'constants' do
    it 'matches the NIIMBOT D110_M 12x40 mm roll at 203 dpi' do
      expect(described_class::WIDTH).to eq(320)
      expect(described_class::HEIGHT).to eq(96)
    end

    it 'has a 5x7 glyph for every letter A-Z' do
      letters = Library::Label::Bitmap::LETTERS
      expect(letters.keys).to eq(('A'..'Z').to_a)
      expect(letters.values.flatten.map(&:size).uniq).to eq([5])
      expect(letters.values.map(&:size).uniq).to eq([7])
      expect(letters.values.flatten.join).to match(/\A[01]+\z/)
    end
  end

  describe '#png' do
    subject(:png) { described_class.new(country: 'Polska').png }

    it 'returns a binary String starting with the PNG signature' do
      expect(png).to be_a(String)
      expect(png.encoding).to eq(Encoding::BINARY)
      expect(png.byteslice(0, 8)).to eq(png_signature)
    end

    it 'is a plain 8-bit grayscale image without alpha' do
      image = MiniMagick::Image.read(png)
      expect(image['%[type]']).to be_in(%w[Grayscale Bilevel])
      expect(image['%[colorspace]']).to eq('Gray')
      expect(image['%[channels]']).to match(/\Agray(\s+[\d.]+)?\z/)
      expect(png.byteslice(16, 10).unpack('NNCC')).to eq([320, 96, 8, 0])
    end

    it 'is 320x96 in landscape (default) orientation' do
      expect(MiniMagick::Image.read(png).dimensions).to eq([320, 96])
    end

    it 'is 96x320 in portrait orientation' do
      image = MiniMagick::Image.read(described_class.new(country: 'Polska', orientation: :portrait).png)
      expect(image.dimensions).to eq([96, 320])
    end

    it 'contains only black and white pixels' do
      expect(landscape_pixels('Włochy').flatten.uniq.sort).to eq([0, 255])
    end

    it 'renders every catalog country as a different picture' do
      pngs = Library::Catalog::COUNTRIES.map { |country| described_class.new(country: country).png }
      expect(pngs).to all(satisfy { |png| png.byteslice(0, 8) == png_signature })
      expect(pngs.uniq.size).to eq(pngs.size)
    end

    it 'renders different images for different countries, including Italy and France' do
      expect(described_class.new(country: 'Włochy').png).not_to eq(described_class.new(country: 'Francja').png)
    end

    it 'renders the same image for the same code' do
      expect(described_class.new(country: 'USA').png).to eq(described_class.new(country: 'USA').png)
    end

    it 'is fast' do
      described_class.new(country: 'Polska').png # warm up
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      described_class.new(country: 'Polska').png
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.5
    end
  end

  describe 'code' do
    it 'is drawn at scale 12 for two letters: 132 x 84 px, centred' do
      expect(described_class.new(country: 'Polska').scale).to eq(12)
    end

    it 'matches the font cells of PL exactly, with nothing else drawn (no flag, no frame)' do
      expect(landscape_pixels('Polska')).to eq(expected_pixels('PL', 12))
    end

    it 'samples every scaled font cell of IT' do
      pixels = landscape_pixels('Włochy')
      left = (320 - (11 * 12)) / 2
      top = (96 - (7 * 12)) / 2
      expect([left, top]).to eq([94, 6])

      'IT'.each_char.with_index do |char, index|
        Library::Label::Bitmap::FONT.fetch(char).each_with_index do |row, row_index|
          row.each_char.with_index do |cell, cell_index|
            x = left + (((index * 6) + cell_index) * 12)
            y = top + (row_index * 12)
            [[0, 0], [11, 0], [0, 11], [11, 11], [5, 6]].each do |dx, dy|
              expect(dark?(pixels[y + dy][x + dx])).to eq(cell == '1')
            end
          end
        end
      end
    end

    it 'keeps a white margin of at least 6 px on all sides' do
      %w[Polska Włochy Francja USA Antarktyda Kirgistan].each do |country|
        left, top, right, bottom = ink_box(landscape_pixels(country))
        expect([left, top, 319 - right, 95 - bottom].min).to be >= 6
      end
    end

    it 'draws the two uppercase letters of the ISO code for every catalog country' do
      Library::Catalog::COUNTRIES.each do |country|
        code = Library::Label::Flags.code(country)
        expect(code).to match(/\A[A-Z]{2}\z/)
        expect(described_class.new(country: country).scale).to eq(12)
      end
    end

    it 'differs between countries with different codes' do
      expect(landscape_pixels('Włochy')).not_to eq(landscape_pixels('Francja'))
    end
  end

  describe 'portrait orientation' do
    it 'is the landscape picture rotated 90 degrees clockwise' do
      portrait = decode(described_class.new(country: 'Włochy', orientation: :portrait).png, 96, 320)
      expect(portrait).to eq(rotate_clockwise(landscape_pixels('Włochy')))
    end
  end

  describe 'validation' do
    it 'raises ArgumentError for a country that is not supported' do
      ['Atlantyda', 'polska', '', nil, :Polska, 42].each do |country|
        expect { described_class.new(country: country) }.to raise_error(ArgumentError), "expected #{country.inspect} to be rejected"
      end
    end

    it 'raises ArgumentError for an unknown orientation' do
      expect { described_class.new(country: 'Polska', orientation: :diagonal) }.to raise_error(ArgumentError, /orientation/)
    end
  end
end
