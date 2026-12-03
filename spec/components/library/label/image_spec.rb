# frozen_string_literal: true

require 'rails_helper'
require_relative 'label_pixels_helper'

RSpec.describe Library::Label::Image do
  include LabelPixelsHelper

  let(:png_signature) { "\x89PNG\r\n\x1A\n".b }

  def landscape_pixels(number)
    decode(described_class.new(number: number).png, 320, 96)
  end

  describe 'constants' do
    it 'matches the NIIMBOT D110_M 12x40 mm roll at 203 dpi' do
      expect(described_class::WIDTH).to eq(320)
      expect(described_class::HEIGHT).to eq(96)
    end

    it 'has a 5x7 glyph for every digit' do
      digits = Library::Label::Bitmap::DIGITS
      expect(digits.keys).to eq(%w[0 1 2 3 4 5 6 7 8 9])
      expect(digits.values.flatten.map(&:size).uniq).to eq([5])
      expect(digits.values.map(&:size).uniq).to eq([7])
    end
  end

  describe '#png' do
    subject(:png) { described_class.new(number: 1234).png }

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
      image = MiniMagick::Image.read(described_class.new(number: 1234, orientation: :portrait).png)
      expect(image.dimensions).to eq([96, 320])
    end

    it 'contains only black and white pixels' do
      expect(landscape_pixels(1234).flatten.uniq.sort).to eq([0, 255])
    end

    it 'renders different images for different numbers' do
      expect(described_class.new(number: 1234).png).not_to eq(described_class.new(number: 1235).png)
    end

    it 'renders the same image for the same number' do
      expect(described_class.new(number: 1234).png).to eq(described_class.new(number: 1234).png)
    end

    it 'accepts a numeric string like an Integer' do
      expect(described_class.new(number: '1234').png).to eq(described_class.new(number: 1234).png)
    end

    it 'is fast' do
      described_class.new(number: 1234).png # warm up
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      described_class.new(number: 1234).png
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.5
    end
  end

  describe 'portrait orientation' do
    it 'is the landscape picture rotated 90 degrees clockwise' do
      portrait = decode(described_class.new(number: 1234, orientation: :portrait).png, 96, 320)
      expect(portrait).to eq(rotate_clockwise(landscape_pixels(1234)))
    end
  end

  describe 'number' do
    it 'is drawn at scale 12 for four digits: 276 x 84 px, centred' do
      expect(described_class.new(number: 1234).scale).to eq(12)

      pixels = landscape_pixels(1234)
      # 4 digits = 4 * 5 + 3 gaps = 23 columns * 12 = 276 px wide (left 22), 7 rows * 12 = 84 px tall (top 6).
      # The '1' has an empty first column (12 px), the '4' fills its last one.
      expect(ink_box(pixels)).to eq([22 + 12, 6, 22 + 276 - 1, 6 + 84 - 1])
    end

    it 'matches the font cells exactly, with nothing else drawn (no barcode)' do
      expect(landscape_pixels(1234)).to eq(expected_pixels('1234', 12))
    end

    it 'samples every scaled font cell of 1234' do
      pixels = landscape_pixels(1234)
      left = (320 - (23 * 12)) / 2
      top = (96 - (7 * 12)) / 2

      '1234'.each_char.with_index do |char, index|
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

    {
      1 => 12, 12 => 12, 123 => 12, 1234 => 12, 12_345 => 10, 123_456 => 8
    }.each do |number, scale|
      it "uses the largest integer scale that fits: #{number} -> #{scale}" do
        label = described_class.new(number: number)
        expect(label.scale).to eq(scale)

        pixels = decode(label.png, 320, 96)
        expect(pixels).to eq(expected_pixels(number.to_s, scale))

        left, top, right, bottom = ink_box(pixels)
        expect([left, top, 319 - right, 95 - bottom].min).to be >= 6
        # one scale step more would break the 6 px margin
        units = (number.to_s.length * 6) - 1
        expect([(96 - 12) / 7, (320 - 12) / units].min).to eq(scale)
        expect(((scale + 1) * 7 > 84) || ((scale + 1) * units > 308)).to be(true)
      end
    end

    it 'keeps a white margin of at least 6 px on all sides and is centred' do
      [1, 12, 123, 1234, 12_345, 987_654_321].each do |number|
        pixels = landscape_pixels(number)
        left, top, right, bottom = ink_box(pixels)
        expect(left).to be >= 6
        expect(top).to be >= 6
        expect(319 - right).to be >= 6
        expect(95 - bottom).to be >= 6
        expect((left - (319 - right)).abs).to be <= 12 # glyph padding columns, at most one scale unit per side
        expect((top - (95 - bottom)).abs).to be <= 12
      end
    end

    it 'draws numbers of 1, 12, 123, 1234 and 12345 as valid PNGs of different pictures' do
      pngs = [1, 12, 123, 1234, 12_345].map { |number| described_class.new(number: number).png }
      pngs.each do |png|
        expect(png.byteslice(0, 8)).to eq(png_signature)
        expect(MiniMagick::Image.read(png).dimensions).to eq([320, 96])
      end
      expect(pngs.uniq.size).to eq(5)
    end

    it 'fits at most 51 digits (scale 1) and rejects longer numbers' do
      expect(described_class.new(number: 10**50).scale).to eq(1)
      expect(described_class.new(number: 10**50).png.byteslice(0, 8)).to eq(png_signature)
      expect { described_class.new(number: 10**51) }.to raise_error(ArgumentError, /fit/)
    end
  end

  describe 'validation' do
    it 'raises ArgumentError for invalid numbers' do
      [0, -5, 1.5, nil, '', 'abc', '12a', '-3', '0', true, [], '0x10'].each do |number|
        expect { described_class.new(number: number) }.to raise_error(ArgumentError), "expected #{number.inspect} to be rejected"
      end
    end

    it 'raises ArgumentError for an unknown orientation' do
      expect { described_class.new(number: 1, orientation: :diagonal) }.to raise_error(ArgumentError, /orientation/)
    end

    it 'raises ArgumentError when the number is too long to fit the label' do
      expect { described_class.new(number: 10**60) }.to raise_error(ArgumentError, /fit/)
    end
  end
end
