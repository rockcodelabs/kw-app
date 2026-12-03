# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Label::Image do
  let(:png_signature) { "\x89PNG\r\n\x1A\n".b }

  # Returns rows of 8-bit gray values decoded by ImageMagick.
  def decode(png, width, height)
    bytes = Tempfile.create(['label', '.png'], binmode: true) do |input|
      input.write(png)
      input.flush

      Tempfile.create(['label', '.gray'], binmode: true) do |output|
        MiniMagick.convert do |tool|
          tool << input.path
          tool.depth 8
          tool << "gray:#{output.path}"
        end
        File.binread(output.path).bytes
      end
    end
    expect(bytes.size).to eq(width * height)
    bytes.each_slice(width).to_a
  end

  def landscape_pixels(number)
    decode(described_class.new(number: number).png, 320, 96)
  end

  def dark?(value)
    value < 128
  end

  def barcode_row(pixels)
    pixels[described_class::BARCODE_TOP + ((described_class::BARCODE_BOTTOM - described_class::BARCODE_TOP) / 2)]
  end

  describe 'constants' do
    it 'matches the NIIMBOT D110_M 12x40 mm roll at 203 dpi' do
      expect(described_class::WIDTH).to eq(320)
      expect(described_class::HEIGHT).to eq(96)
    end
  end

  describe '#png' do
    subject(:png) { described_class.new(number: 1234).png }

    it 'returns a binary String starting with the PNG signature' do
      expect(png).to be_a(String)
      expect(png.encoding).to eq(Encoding::BINARY)
      expect(png.byteslice(0, 8)).to eq(png_signature)
    end

    it 'is a plain grayscale image without alpha' do
      image = MiniMagick::Image.read(png)
      expect(image['%[type]']).to be_in(%w[Grayscale Bilevel])
      expect(image['%[colorspace]']).to eq('Gray')
      expect(image['%[channels]']).to eq('gray')
    end

    it 'is 320x96 in landscape (default) orientation' do
      image = MiniMagick::Image.read(png)
      expect([image.width, image.height]).to eq([320, 96])
    end

    it 'is 96x320 in portrait orientation' do
      image = MiniMagick::Image.read(described_class.new(number: 1234, orientation: :portrait).png)
      expect([image.width, image.height]).to eq([96, 320])
    end

    it 'contains only black and white pixels, neither entirely white nor entirely black' do
      values = landscape_pixels(1234).flatten.uniq.sort
      expect(values).to eq([0, 255])
    end

    it 'renders numbers of different lengths' do
      [1, 12, 123, 1234, 12_345, 123_456, 9_999_999].each do |number|
        png = described_class.new(number: number).png
        expect(png.byteslice(0, 8)).to eq(png_signature)
        expect(MiniMagick::Image.read(png).dimensions).to eq([320, 96])
      end
    end

    it 'renders different images for different numbers' do
      expect(described_class.new(number: 1234).png).not_to eq(described_class.new(number: 1235).png)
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
      landscape = landscape_pixels(1234)
      portrait = decode(described_class.new(number: 1234, orientation: :portrait).png, 96, 320)

      320.times do |y|
        96.times do |x|
          expect(portrait[y][x]).to eq(landscape[95 - x][y])
        end
      end
    end
  end

  describe 'barcode' do
    let(:pixels) { landscape_pixels(1234) }
    let(:modules) { Library::Label::Code128.modules('1234') }
    let(:label) { described_class.new(number: 1234) }

    it 'uses 4 px modules for four digits (57 modules + 20 quiet = 308 px)' do
      expect(label.module_width).to eq(4)
    end

    it 'has exactly the expected number of dark columns' do
      top = described_class::BARCODE_TOP
      bottom = described_class::BARCODE_BOTTOM

      dark_columns = (0...320).select do |x|
        column = (top...bottom).map { |y| pixels[y][x] }
        expect(column.map { |value| dark?(value) }.uniq.size).to eq(1) # bars span the full barcode height
        dark?(column.first)
      end

      expect(dark_columns.size).to eq(modules.count(1) * 4)
    end

    it 'decodes from the middle row back to Code128.modules with a quiet zone' do
      row = barcode_row(pixels).map { |value| dark?(value) }
      first = row.index(true)
      last = row.rindex(true)

      runs = row[first..last].chunk_while { |a, b| a == b }.map(&:size)
      module_width = runs.min
      expect(module_width).to eq(4)
      expect(runs.all? { |run| (run % module_width).zero? }).to be(true)

      decoded = row[first..last].each_slice(module_width).map { |slice| slice.first ? 1 : 0 }
      expect(decoded).to eq(modules)
      expect(first).to be >= 10 * module_width
      expect(row.size - 1 - last).to be >= 10 * module_width
      expect(first).to eq((320 - (modules.size * module_width)) / 2)
    end

    it 'keeps the quiet zone and the barcode within the width for every supported length' do
      [1, 12, 123, 12_345, 123_456, 1_234_567_890].each do |number|
        label = described_class.new(number: number)
        modules = Library::Label::Code128.modules(number.to_s)
        expect(label.module_width).to be >= 1
        expect((modules.size + 20) * label.module_width).to be <= 320

        row = barcode_row(decode(label.png, 320, 96)).map { |value| dark?(value) }
        first = row.index(true)
        expect(first).to be >= 10 * label.module_width
        expect(row.size - 1 - row.rindex(true)).to be >= 10 * label.module_width
        expect(row[first...(first + (modules.size * label.module_width))].each_slice(label.module_width).map { |s| s.first ? 1 : 0 }).to eq(modules)
      end
    end

    it 'uses the largest module width that fits' do
      expect(described_class.new(number: 1).module_width).to eq(4)
      expect(described_class.new(number: 12).module_width).to eq(4)
      expect(described_class.new(number: 123_456).module_width).to eq(3)
      expect(described_class.new(number: 1_234_567_890).module_width).to eq(2)
    end
  end

  describe 'text' do
    let(:pixels) { landscape_pixels(1234) }
    let(:label) { described_class.new(number: 1234) }

    it 'draws the digits large and centered with the built-in font' do
      scale = label.text_scale
      expect(scale).to eq(6)

      units = (4 * 5) + 3
      left = (320 - (units * scale)) / 2
      top = described_class::MARGIN + ((described_class::TEXT_HEIGHT_LIMIT - (7 * scale)) / 2)

      '1234'.each_char.with_index do |char, index|
        described_class::FONT.fetch(char).each_with_index do |row, row_index|
          row.each_char.with_index do |cell, cell_index|
            x = left + (((index * 6) + cell_index) * scale)
            y = top + (row_index * scale)
            expected = cell == '1'
            # every pixel of the scaled cell must match
            scale.times do |dy|
              scale.times do |dx|
                expect(dark?(pixels[y + dy][x + dx])).to eq(expected)
              end
            end
          end
        end
      end
    end

    it 'keeps the text above the barcode with a white gap' do
      text_rows = (0...described_class::TEXT_AREA_HEIGHT).select { |y| pixels[y].any? { |value| dark?(value) } }
      expect(text_rows).not_to be_empty
      expect(text_rows.max).to be < described_class::TEXT_AREA_HEIGHT - described_class::MARGIN

      gap = (described_class::TEXT_AREA_HEIGHT...described_class::BARCODE_TOP)
      expect(gap.all? { |y| pixels[y].none? { |value| dark?(value) } }).to be(true)
    end

    it 'draws all ten digits without error' do
      expect { described_class.new(number: 1_234_567_890).png }.not_to raise_error
      expect(described_class::FONT.keys).to eq(%w[0 1 2 3 4 5 6 7 8 9])
      expect(described_class::FONT.values.flatten.map(&:size).uniq).to eq([5])
      expect(described_class::FONT.values.map(&:size).uniq).to eq([7])
    end
  end

  describe 'validation' do
    it 'raises ArgumentError for invalid numbers' do
      [0, -5, 1.5, nil, '', 'abc', '12a', '-3', '0', true, [], '0x10'].each do |number|
        expect { described_class.new(number: number) }.to raise_error(ArgumentError), "expected #{number.inspect} to be rejected"
      end
    end

    it 'raises ArgumentError for an unknown orientation' do
      expect { described_class.new(number: 1, orientation: :diagonal) }.to raise_error(ArgumentError)
    end

    it 'raises ArgumentError when the code cannot fit the label' do
      expect { described_class.new(number: 10**60) }.to raise_error(ArgumentError, /fit/)
    end
  end
end
