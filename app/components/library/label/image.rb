# frozen_string_literal: true

module Library
  module Label
    # Renders a library number label for the NIIMBOT D110_M 12x40 mm roll at 203 dpi: only the big number,
    # no barcode. The digits come from the built-in bitmap font of Library::Label::Bitmap, drawn at the largest
    # integer scale that fits the 320x96 canvas with a margin of at least Bitmap::MARGIN px, centred.
    class Image
      WIDTH = Bitmap::WIDTH
      HEIGHT = Bitmap::HEIGHT
      ORIENTATIONS = Bitmap::ORIENTATIONS

      # @param number [Integer, String] positive library number
      # @param orientation [Symbol] :landscape (320x96) or :portrait (96x320, rotated clockwise)
      # @raise [ArgumentError] for an invalid number or orientation, or a number too long to fit
      def initialize(number:, orientation: :landscape)
        @number = parse_number(number)
        @orientation = Bitmap.orientation!(orientation)
        @text = @number.to_s
        @scale = Bitmap.scale_for(@text)
      end

      # Integer scale of the 5x7 digit font.
      attr_reader :scale

      # @return [String] binary PNG, 8-bit grayscale without alpha, profile or metadata
      def png
        Bitmap.png(@text, @scale, @orientation)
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
    end
  end
end
