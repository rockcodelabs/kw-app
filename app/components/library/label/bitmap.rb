# frozen_string_literal: true

require 'mini_magick'
require 'tempfile'

module Library
  module Label
    # Shared plumbing of Library::Label::Image and Library::Label::FlagImage: a built-in 5x7 bitmap font
    # (digits and A-Z, so no system font is needed), the layout of one line of text on the NIIMBOT D110_M
    # 12x40 mm roll at 203 dpi (320x96 px landscape, thermal black/white only) and the conversion of the
    # pixel buffer to PNG through a PGM tempfile and ImageMagick.
    module Bitmap
      WIDTH = 320
      HEIGHT = 96
      ORIENTATIONS = %i[landscape portrait].freeze

      MARGIN = 6 # minimum white border on every side of the text

      GLYPH_WIDTH = 5
      GLYPH_HEIGHT = 7
      GLYPH_SPACING = 1

      WHITE = 255
      BLACK = 0

      DIGITS = {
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

      LETTERS = {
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

      FONT = DIGITS.merge(LETTERS).freeze

      class << self
        # @return [Symbol] validated orientation
        def orientation!(value)
          orientation = value.to_s.to_sym
          raise ArgumentError, "orientation must be one of #{ORIENTATIONS.join(', ')}" unless ORIENTATIONS.include?(orientation)

          orientation
        end

        # Largest integer font scale at which the text fits the canvas with at least MARGIN px on every side.
        # @return [Integer] scale >= 1
        # @raise [ArgumentError] if a character has no glyph or the text does not fit even at scale 1
        def scale_for(text)
          unknown = text.each_char.reject { |char| FONT.key?(char) }
          raise ArgumentError, "no glyph for #{unknown.uniq.join.inspect}" unless text.length.positive? && unknown.empty?

          scale = [(HEIGHT - (2 * MARGIN)) / GLYPH_HEIGHT, (WIDTH - (2 * MARGIN)) / units(text)].min
          raise ArgumentError, "#{text} is too long to fit the label" if scale < 1

          scale
        end

        # @param text [String] characters from FONT
        # @param scale [Integer] result of scale_for(text)
        # @param orientation [Symbol] :landscape (320x96) or :portrait (96x320, rotated clockwise)
        # @return [String] binary PNG, 8-bit bilevel grayscale without alpha, profile or metadata
        def png(text, scale, orientation)
          pixels = draw(text, scale)
          pixels = rotate_clockwise(pixels) if orientation == :portrait
          width, height = orientation == :portrait ? [HEIGHT, WIDTH] : [WIDTH, HEIGHT]
          convert(pixels, width, height)
        end

        private

        def units(text)
          (text.length * GLYPH_WIDTH) + ((text.length - 1) * GLYPH_SPACING)
        end

        # Landscape pixel buffer: WIDTH * HEIGHT bytes, row by row; the text is centred on both axes.
        def draw(text, scale)
          buffer = WHITE.chr.b * (WIDTH * HEIGHT)
          left = (WIDTH - (units(text) * scale)) / 2
          top = (HEIGHT - (GLYPH_HEIGHT * scale)) / 2

          text.each_char.with_index do |char, index|
            glyph_left = left + (index * (GLYPH_WIDTH + GLYPH_SPACING) * scale)
            FONT.fetch(char).each_with_index do |row, row_index|
              row.each_char.with_index do |cell, cell_index|
                next if cell == '0'

                fill(buffer, glyph_left + (cell_index * scale), top + (row_index * scale), scale)
              end
            end
          end
          buffer
        end

        def fill(buffer, x, y, size)
          size.times do |dy|
            buffer[((y + dy) * WIDTH) + x, size] = BLACK.chr.b * size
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
end
