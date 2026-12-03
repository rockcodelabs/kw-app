# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Label::FlagImage do
  let(:png_signature) { "\x89PNG\r\n\x1A\n".b }

  # Returns rows of 8-bit gray values decoded by ImageMagick.
  def decode(png, width, height)
    bytes = Tempfile.create(['flag_label', '.png'], binmode: true) do |input|
      input.write(png)
      input.flush
      decode_file(input.path)
    end
    expect(bytes.size).to eq(width * height)
    bytes.each_slice(width).to_a
  end

  def decode_file(path)
    Tempfile.create(['flag_label', '.gray'], binmode: true) do |output|
      MiniMagick.convert do |tool|
        tool << path.to_s
        tool.colorspace 'Gray'
        tool.depth 8
        tool << "gray:#{output.path}"
      end
      File.binread(output.path).bytes
    end
  end

  def landscape_pixels(country)
    decode(described_class.new(country: country).png, 320, 96)
  end

  def dark?(value)
    value < 128
  end

  describe 'constants' do
    it 'matches the NIIMBOT D110_M 12x40 mm roll at 203 dpi' do
      expect(described_class::WIDTH).to eq(320)
      expect(described_class::HEIGHT).to eq(96)
    end

    it 'has a 5x7 glyph for every letter A-Z' do
      expect(described_class::FONT.keys).to eq(('A'..'Z').to_a)
      expect(described_class::FONT.values.flatten.map(&:size).uniq).to eq([5])
      expect(described_class::FONT.values.map(&:size).uniq).to eq([7])
      expect(described_class::FONT.values.flatten.join).to match(/\A[01]+\z/)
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
      expect(image['%[channels]']).to eq('gray')
      expect(png.byteslice(16, 10).unpack('NNCC')).to eq([320, 96, 8, 0])
    end

    it 'is 320x96 in landscape (default) orientation' do
      image = MiniMagick::Image.read(png)
      expect([image.width, image.height]).to eq([320, 96])
    end

    it 'is 96x320 in portrait orientation' do
      image = MiniMagick::Image.read(described_class.new(country: 'Polska', orientation: :portrait).png)
      expect([image.width, image.height]).to eq([96, 320])
    end

    it 'contains only black and white pixels' do
      expect(landscape_pixels('Włochy').flatten.uniq.sort).to eq([0, 255])
    end

    it 'renders every catalog country' do
      Library::Catalog::COUNTRIES.each do |country|
        png = described_class.new(country: country).png
        expect(png.byteslice(0, 8)).to eq(png_signature)
        expect(MiniMagick::Image.read(png).dimensions).to eq([320, 96])
      end
    end

    it 'renders different images for different countries, including Italy and France' do
      pngs = Library::Catalog::COUNTRIES.map { |country| described_class.new(country: country).png }
      expect(pngs.uniq.size).to eq(pngs.size)
      expect(described_class.new(country: 'Włochy').png).not_to eq(described_class.new(country: 'Francja').png)
    end

    it 'is deterministic' do
      expect(described_class.new(country: 'USA').png).to eq(described_class.new(country: 'USA').png)
    end

    it 'is fast' do
      described_class.new(country: 'Polska').png # warm up
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      described_class.new(country: 'Polska').png
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.5
    end
  end

  describe 'flag area' do
    let(:left) { described_class::FLAG_LEFT }
    let(:frame) { described_class::FRAME }

    %w[Polska Włochy Francja USA Nepal Antarktyda].each do |country|
      it "shows the committed asset pixels of #{country} inside a black frame" do
        pixels = landscape_pixels(country)
        asset = decode_file(Library::Label::Flags.asset_path(country)).each_slice(128).to_a

        96.times do |y|
          128.times do |x|
            on_frame = x < frame || x >= 128 - frame || y < frame || y >= 96 - frame
            expected = on_frame ? 0 : asset[y][x]
            expect(pixels[y][left + x]).to eq(expected), "pixel #{x},#{y} differs"
          end
        end
      end
    end

    it 'keeps the left margin and the gap to the code white' do
      pixels = landscape_pixels('Polska')
      expect(pixels.flat_map { |row| row[0...left] }.uniq).to eq([255])
      gap = (left + 128)...described_class::CODE_LEFT
      expect(pixels.flat_map { |row| row[gap] }.uniq).to eq([255])
    end
  end

  describe 'code area' do
    let(:pixels) { landscape_pixels('Polska') }
    let(:label) { described_class.new(country: 'Polska') }

    it 'contains dark pixels, large and inside the margins' do
      area = pixels.map { |row| row[described_class::CODE_LEFT...320] }
      dark_rows = area.each_index.select { |y| area[y].any? { |value| dark?(value) } }
      dark_cols = (0...area.first.size).select { |x| area.any? { |row| dark?(row[x]) } }

      expect(dark_rows).not_to be_empty
      expect(dark_rows.min).to be >= described_class::CODE_VERTICAL_MARGIN
      expect(dark_rows.max).to be < 96 - described_class::CODE_VERTICAL_MARGIN
      expect(dark_cols.min).to be >= 0
      expect(dark_cols.max).to be < area.first.size - described_class::CODE_MARGIN
      expect(dark_rows.size).to be >= 60
    end

    it 'draws the uppercase ISO code with the largest integer scale that fits, vertically centred' do
      scale = label.scale
      expect(scale).to eq(12)

      units = (2 * 5) + 1
      left = described_class::CODE_LEFT + ((described_class::CODE_AREA_WIDTH - (units * scale)) / 2)
      top = described_class::CODE_VERTICAL_MARGIN + ((described_class::CODE_AREA_HEIGHT - (7 * scale)) / 2)
      expect(top).to eq((96 - (7 * scale)) / 2)

      'PL'.each_char.with_index do |char, index|
        described_class::FONT.fetch(char).each_with_index do |row, row_index|
          row.each_char.with_index do |cell, cell_index|
            x = left + (((index * 6) + cell_index) * scale)
            y = top + (row_index * scale)
            expected = cell == '1'
            scale.times do |dy|
              scale.times do |dx|
                expect(dark?(pixels[y + dy][x + dx])).to eq(expected)
              end
            end
          end
        end
      end
    end

    it 'differs between countries with different codes' do
      expect(landscape_pixels('Włochy').map { |row| row[described_class::CODE_LEFT...320] })
        .not_to eq(landscape_pixels('Francja').map { |row| row[described_class::CODE_LEFT...320] })
    end
  end

  describe 'portrait orientation' do
    it 'is the landscape picture rotated 90 degrees clockwise' do
      landscape = landscape_pixels('Włochy')
      portrait = decode(described_class.new(country: 'Włochy', orientation: :portrait).png, 96, 320)

      320.times do |y|
        96.times do |x|
          expect(portrait[y][x]).to eq(landscape[95 - x][y])
        end
      end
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
