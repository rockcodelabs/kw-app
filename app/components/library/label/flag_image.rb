# frozen_string_literal: true

require 'mini_magick'
require 'tempfile'

module Library
  module Label
    # Renders a country flag label for the NIIMBOT D110_M 12x40 mm roll at 203 dpi (black-and-white thermal):
    # the pre-rendered 128x96 1-bit flag on the left in a black frame and the big ISO 3166 alpha-2 code on the
    # right (colour is lost in black and white, e.g. Italy vs France, so the code disambiguates).
    # The code is drawn from a built-in 5x7 bitmap font so no system font is needed. Same output format as
    # Library::Label::Image: the picture is composed as a pixel buffer and converted to PNG by ImageMagick.
    class FlagImage
      WIDTH = 320
      HEIGHT = 96
      ORIENTATIONS = %i[landscape portrait].freeze

      FLAG_WIDTH = 128
      FLAG_HEIGHT = 96
      FLAG_LEFT = 4
      FRAME = 2 # black frame drawn over the outer pixels of the flag so white-heavy flags stay visible

      CODE_MARGIN = 8 # gap between the flag and the code and between the code and the label edge
      CODE_VERTICAL_MARGIN = 6
      CODE_LEFT = FLAG_LEFT + FLAG_WIDTH + CODE_MARGIN
      CODE_AREA_WIDTH = WIDTH - CODE_LEFT - CODE_MARGIN
      CODE_AREA_HEIGHT = HEIGHT - (2 * CODE_VERTICAL_MARGIN)

      GLYPH_WIDTH = 5
      GLYPH_HEIGHT = 7
      GLYPH_SPACING = 1

      WHITE = 255
      BLACK = 0

      FONT = {
        'A' => %w[01110 10001 10001 11111 10001 10001 10001],
        'B' => %w[11110 10001 10001 11110 10001 10001 11110],
        'C' => %w[01110 10001 10000 10000 10000 10001 01110],
        'D' => %w[11110 10001 10001 10001 10001 10001 11110],
        'E' => %w[11111 10000 10000 11110 10000 10000 11111],
        'F' => %w[11111 10000 10000 11110 10000 10000 10000],
        'G' => %w[01110 10001 10000 10111 10001 10001 01111],
        'H' => %w[10001 10001 10001 11111 10001 10001 10001],
        'I' => %w[01110 00100 00100 00100 00100 00100 01110],
        'J' => %w[00111 00010 00010 00010 00010 10010 01100],
        'K' => %w[10001 10010 10100 11000 10100 10010 10001],
        'L' => %w[10000 10000 10000 10000 10000 10000 11111],
        'M' => %w[10001 11011 10101 10101 10001 10001 10001],
        'N' => %w[10001 11001 10101 10011 10001 10001 10001],
        'O' => %w[01110 10001 10001 10001 10001 10001 01110],
        'P' => %w[11110 10001 10001 11110 10000 10000 10000],
        'Q' => %w[01110 10001 10001 10001 10101 10010 01101],
        'R' => %w[11110 10001 10001 11110 10100 10010 10001],
        'S' => %w[01111 10000 10000 01110 00001 00001 11110],
        'T' => %w[11111 00100 00100 00100 00100 00100 00100],
        'U' => %w[10001 10001 10001 10001 10001 10001 01110],
        'V' => %w[10001 10001 10001 10001 10001 01010 00100],
        'W' => %w[10001 10001 10001 10101 10101 11011 10001],
        'X' => %w[10001 10001 01010 00100 01010 10001 10001],
        'Y' => %w[10001 10001 01010 00100 00100 00100 00100],
        'Z' => %w[11111 00001 00010 00100 01000 10000 11111]
      }.freeze

      @flag_cache = {}
      @flag_cache_mutex = Mutex.new

      class << self
        # Decoded 128x96 gray pixels (one byte per pixel, 0 or 255) of a committed flag asset, memoized.
        def flag_pixels(path)
          @flag_cache_mutex.synchronize { @flag_cache[path.to_s] ||= decode_flag(path).freeze }
        end

        private

        def decode_flag(path)
          # Tempfile instead of a pipe: Open3 transcodes piped binary data when Encoding.default_internal is set.
          Tempfile.create(['flag', '.pgm'], binmode: true) do |output|
            MiniMagick.convert do |tool|
              tool << path.to_s
              tool.colorspace 'Gray'
              tool.depth 8
              tool << "pgm:#{output.path}"
            end
            data = File.binread(output.path)
            header = "P5\n#{FLAG_WIDTH} #{FLAG_HEIGHT}\n255\n".b
            raise ArgumentError, "flag asset #{path} is not #{FLAG_WIDTH}x#{FLAG_HEIGHT}" unless data.start_with?(header) && data.bytesize == header.bytesize + (FLAG_WIDTH * FLAG_HEIGHT)

            data.byteslice(header.bytesize, FLAG_WIDTH * FLAG_HEIGHT)
          end
        end
      end

      # @param country [String] Polish catalog country name (see Library::Label::Flags::CODES)
      # @param orientation [Symbol] :landscape (320x96) or :portrait (96x320, rotated clockwise)
      def initialize(country:, orientation: :landscape)
        raise ArgumentError, "unsupported country: #{country.inspect}" unless Flags.supported?(country)

        @country = country
        @code = Flags.code(country)
        @orientation = orientation.to_s.to_sym
        raise ArgumentError, "orientation must be one of #{ORIENTATIONS.join(', ')}" unless ORIENTATIONS.include?(@orientation)

        @scale = [CODE_AREA_HEIGHT / GLYPH_HEIGHT, CODE_AREA_WIDTH / text_units].min
        raise ArgumentError, "code #{@code} is too long to fit the label" if @scale < 1
      end

      # Integer scale of the 5x7 letter font.
      attr_reader :scale

      # @return [String] binary PNG, 8-bit grayscale without alpha, profile or metadata
      def png
        pixels = draw
        pixels = rotate_clockwise(pixels) if @orientation == :portrait
        width, height = @orientation == :portrait ? [HEIGHT, WIDTH] : [WIDTH, HEIGHT]
        convert(pixels, width, height)
      end

      private

      def text_units
        (@code.length * GLYPH_WIDTH) + ((@code.length - 1) * GLYPH_SPACING)
      end

      # Landscape pixel buffer: WIDTH * HEIGHT bytes, row by row.
      def draw
        buffer = (WHITE.chr.b * (WIDTH * HEIGHT))
        draw_flag(buffer)
        draw_code(buffer)
        buffer
      end

      def draw_flag(buffer)
        flag = self.class.flag_pixels(Flags.asset_path(@country))
        FLAG_HEIGHT.times do |y|
          buffer[(y * WIDTH) + FLAG_LEFT, FLAG_WIDTH] = flag.byteslice(y * FLAG_WIDTH, FLAG_WIDTH)
        end

        fill(buffer, FLAG_LEFT, 0, FLAG_WIDTH, FRAME)
        fill(buffer, FLAG_LEFT, FLAG_HEIGHT - FRAME, FLAG_WIDTH, FRAME)
        fill(buffer, FLAG_LEFT, 0, FRAME, FLAG_HEIGHT)
        fill(buffer, FLAG_LEFT + FLAG_WIDTH - FRAME, 0, FRAME, FLAG_HEIGHT)
      end

      def draw_code(buffer)
        left = CODE_LEFT + ((CODE_AREA_WIDTH - (text_units * @scale)) / 2)
        top = CODE_VERTICAL_MARGIN + ((CODE_AREA_HEIGHT - (GLYPH_HEIGHT * @scale)) / 2)

        @code.each_char.with_index do |char, index|
          glyph_left = left + (index * (GLYPH_WIDTH + GLYPH_SPACING) * @scale)
          FONT.fetch(char).each_with_index do |row, row_index|
            row.each_char.with_index do |cell, cell_index|
              next if cell == '0'

              fill(buffer, glyph_left + (cell_index * @scale), top + (row_index * @scale), @scale, @scale)
            end
          end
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
