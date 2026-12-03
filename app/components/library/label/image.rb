# frozen_string_literal: true

require 'mini_magick'
require 'tempfile'

module Library
  module Label
    # Renders a library number label (big digits + Code 128 barcode) for the NIIMBOT D110_M
    # 12x40 mm roll at 203 dpi. Digits are drawn from a built-in bitmap font so no system font
    # is needed. The picture is composed as a pixel buffer and converted to PNG by ImageMagick.
    class Image
      WIDTH = 320
      HEIGHT = 96
      ORIENTATIONS = %i[landscape portrait].freeze

      MARGIN = 3
      TEXT_AREA_HEIGHT = 53 # ~55% of HEIGHT
      TEXT_HEIGHT_LIMIT = TEXT_AREA_HEIGHT - (2 * MARGIN)
      BARCODE_TOP = TEXT_AREA_HEIGHT + MARGIN
      BARCODE_BOTTOM = HEIGHT - MARGIN # exclusive
      QUIET_ZONE_MODULES = 10

      GLYPH_WIDTH = 5
      GLYPH_HEIGHT = 7
      GLYPH_SPACING = 1
      TEXT_SIDE_MARGIN = 4

      WHITE = 255
      BLACK = 0

      FONT = {
        '0' => %w[01110 10001 10011 10101 11001 10001 01110],
        '1' => %w[00100 01100 00100 00100 00100 00100 01110],
        '2' => %w[01110 10001 00001 00010 00100 01000 11111],
        '3' => %w[11111 00010 00100 00010 00001 10001 01110],
        '4' => %w[00010 00110 01010 10010 11111 00010 00010],
        '5' => %w[11111 10000 11110 00001 00001 10001 01110],
        '6' => %w[00110 01000 10000 11110 10001 10001 01110],
        '7' => %w[11111 00001 00010 00100 01000 01000 01000],
        '8' => %w[01110 10001 10001 01110 10001 10001 01110],
        '9' => %w[01110 10001 10001 01111 00001 00010 01100]
      }.freeze

      # @param number [Integer, String] positive library number
      # @param orientation [Symbol] :landscape (320x96) or :portrait (96x320, rotated clockwise)
      def initialize(number:, orientation: :landscape)
        @number = parse_number(number)
        @orientation = orientation.to_s.to_sym
        raise ArgumentError, "orientation must be one of #{ORIENTATIONS.join(', ')}" unless ORIENTATIONS.include?(@orientation)

        @text = @number.to_s
        @modules = Code128.modules(@text)
        @module_width = WIDTH / (@modules.size + (2 * QUIET_ZONE_MODULES))
        raise ArgumentError, "number #{@text} is too long to fit the label" if @module_width < 1

        @text_scale = [(TEXT_HEIGHT_LIMIT / GLYPH_HEIGHT), (WIDTH - (2 * TEXT_SIDE_MARGIN)) / text_units].min
        raise ArgumentError, "number #{@text} is too long to fit the label" if @text_scale < 1
      end

      # Integer pixel width of one barcode module.
      attr_reader :module_width

      # Integer scale of the 5x7 digit font.
      attr_reader :text_scale

      # @return [String] binary PNG, 8-bit grayscale without alpha, profile or metadata
      def png
        pixels = draw
        pixels = rotate_clockwise(pixels) if @orientation == :portrait
        width, height = @orientation == :portrait ? [HEIGHT, WIDTH] : [WIDTH, HEIGHT]
        convert(pixels, width, height)
      end

      private


      def parse_number(number)
        value =
          case number
          when Integer then number
          when String then number.match?(/\A\d+\z/) ? Integer(number, 10) : nil
          end
        raise ArgumentError, 'number must be a positive integer' unless value&.positive?

        value
      end

      def text_units
        (@text.length * GLYPH_WIDTH) + ((@text.length - 1) * GLYPH_SPACING)
      end

      # Landscape pixel buffer: WIDTH * HEIGHT bytes, row by row.
      def draw
        buffer = (WHITE.chr.b * (WIDTH * HEIGHT))
        draw_text(buffer)
        draw_barcode(buffer)
        buffer
      end

      def draw_text(buffer)
        left = (WIDTH - (text_units * @text_scale)) / 2
        top = MARGIN + ((TEXT_HEIGHT_LIMIT - (GLYPH_HEIGHT * @text_scale)) / 2)

        @text.each_char.with_index do |char, index|
          glyph_left = left + (index * (GLYPH_WIDTH + GLYPH_SPACING) * @text_scale)
          FONT.fetch(char).each_with_index do |row, row_index|
            row.each_char.with_index do |cell, cell_index|
              next if cell == '0'

              fill(buffer, glyph_left + (cell_index * @text_scale), top + (row_index * @text_scale), @text_scale, @text_scale)
            end
          end
        end
      end

      def draw_barcode(buffer)
        left = (WIDTH - (@modules.size * @module_width)) / 2
        height = BARCODE_BOTTOM - BARCODE_TOP

        @modules.each_with_index do |bar, index|
          fill(buffer, left + (index * @module_width), BARCODE_TOP, @module_width, height) if bar == 1
        end
      end

      def fill(buffer, x, y, width, height)
        height.times do |dy|
          buffer[((y + dy) * WIDTH) + x, width] = BLACK.chr.b * width
        end
      end

      # Rotates a WIDTH x HEIGHT buffer by 90 degrees clockwise into a HEIGHT x WIDTH buffer.
      def rotate_clockwise(buffer)
        bytes = buffer.bytes
        Array.new(WIDTH) { |new_y| (HEIGHT - 1).downto(0).map { |old_y| bytes[(old_y * WIDTH) + new_y] } }.flatten.pack('C*')
      end

      def convert(pixels, width, height)
        pgm = "P5\n#{width} #{height}\n255\n".b + pixels

        # Tempfiles instead of pipes: Open3 transcodes piped binary data when Encoding.default_internal is set.
        Tempfile.create(['label', '.pgm'], binmode: true) do |input|
          input.write(pgm)
          input.flush

          Tempfile.create(['label', '.png'], binmode: true) do |output|
            MiniMagick.convert do |tool|
              tool << input.path
              tool.colorspace 'Gray'
              tool.depth 8
              tool.define 'png:color-type=0'
              tool.strip
              tool << "png:#{output.path}"
            end
            File.binread(output.path)
          end
        end
      end
    end
  end
end
