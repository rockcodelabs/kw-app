# frozen_string_literal: true

require 'rails_helper'

# Shared helpers of the label image specs: decodes PNGs to gray pixel rows and builds the picture expected for a
# text from the font cells, independently of the implementation's drawing code.
module LabelPixelsHelper
  WIDTH = 320
  HEIGHT = 96
  MARGIN = 6

  # Rows of 8-bit gray values decoded by ImageMagick.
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

  def dark?(value)
    value < 128
  end

  # 320x96 rows of 0/255 with each font cell of the text painted as a scale x scale square.
  def expected_pixels(text, scale)
    rows = Array.new(HEIGHT) { Array.new(WIDTH, 255) }
    units = (text.length * 5) + (text.length - 1)
    left = (WIDTH - (units * scale)) / 2
    top = (HEIGHT - (7 * scale)) / 2

    text.each_char.with_index do |char, index|
      Library::Label::Bitmap::FONT.fetch(char).each_with_index do |font_row, row_index|
        font_row.each_char.with_index do |cell, cell_index|
          next unless cell == '1'

          x = left + (((index * 6) + cell_index) * scale)
          y = top + (row_index * scale)
          scale.times { |dy| scale.times { |dx| rows[y + dy][x + dx] = 0 } }
        end
      end
    end
    rows
  end

  # [left, top, right, bottom] of the dark pixels (inclusive)
  def ink_box(pixels)
    rows = pixels.each_index.select { |y| pixels[y].any? { |value| dark?(value) } }
    columns = (0...pixels.first.size).select { |x| pixels.any? { |row| dark?(row[x]) } }
    [columns.min, rows.min, columns.max, rows.max]
  end

  def rotate_clockwise(pixels)
    pixels.reverse.transpose
  end
end
