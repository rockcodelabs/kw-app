# frozen_string_literal: true

module Library
  module Label
    # Renders a country label for the NIIMBOT D110_M 12x40 mm roll at 203 dpi (black-and-white thermal): only the
    # two-letter uppercase ISO 3166 alpha-2 code, no flag picture. The code is drawn with the built-in 5x7 bitmap
    # font of Library::Label::Bitmap at the largest integer scale that fits the 320x96 canvas with a margin of at
    # least Bitmap::MARGIN px, centred.
    class FlagImage
      WIDTH = Bitmap::WIDTH
      HEIGHT = Bitmap::HEIGHT
      ORIENTATIONS = Bitmap::ORIENTATIONS

      # @param country [String] Polish catalog country name (see Library::Label::Flags::CODES)
      # @param orientation [Symbol] :landscape (320x96) or :portrait (96x320, rotated clockwise)
      # @raise [ArgumentError] for an unsupported country or an invalid orientation
      def initialize(country:, orientation: :landscape)
        raise ArgumentError, "unsupported country: #{country.inspect}" unless Flags.supported?(country)

        @code = Flags.code(country)
        @orientation = Bitmap.orientation!(orientation)
        @scale = Bitmap.scale_for(@code)
      end

      # Integer scale of the 5x7 letter font.
      attr_reader :scale

      # @return [String] binary PNG, 8-bit grayscale without alpha, profile or metadata
      def png
        Bitmap.png(@code, @scale, @orientation)
      end
    end
  end
end
