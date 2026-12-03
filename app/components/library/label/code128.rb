# frozen_string_literal: true

module Library
  module Label
    # Pure Ruby Code 128 encoder (ISO/IEC 15417). Supports ASCII 32..126 via Code Set B and
    # uses Code Set C for strings made only of digits with an even length.
    class Code128
      # Bar/space widths for symbol values 0..105 and the stop symbol (106), starting with a bar.
      PATTERNS = %w[
        212222 222122 222221 121223 121322 131222 122213 122312 132212 221213
        221312 231212 112232 122132 122231 113222 123122 123221 223211 221132
        221231 213212 223112 312131 311222 321122 321221 312212 322112 322211
        212123 212321 232121 111323 131123 131321 112313 132113 132311 211313
        231113 231311 112133 112331 132131 113123 113321 133121 313121 211331
        231131 213113 213311 213131 311123 311321 331121 312113 312311 332111
        314111 221411 431111 111224 111422 121124 121421 141122 141221 112214
        112412 122114 122411 142112 142211 241211 221114 413111 241112 134111
        111242 121142 121241 114212 124112 124211 411212 421112 421211 212141
        214121 412121 111143 111341 131141 114113 114311 411113 411311 113141
        114131 311141 411131 211412 211214 211232 2331112
      ].freeze

      START_B = 104
      START_C = 105
      STOP = 106
      CHECKSUM_MODULO = 103

      PRINTABLE = /\A[ -~]+\z/.freeze
      DIGITS = /\A\d+\z/.freeze

      # @param text [String] ASCII 32..126, non-empty
      # @return [Array<Integer>] 0/1 modules (1 = bar) of the complete symbol, without quiet zone
      def self.modules(text)
        new(text).modules
      end

      def initialize(text)
        unless text.is_a?(String) && text.match?(PRINTABLE)
          raise ArgumentError, 'Code 128 text must be a non-empty string of ASCII characters 32..126'
        end

        @text = text
      end

      def modules
        symbols = values + [checksum, STOP]
        symbols.flat_map { |value| expand(PATTERNS.fetch(value)) }
      end

      # Symbol values without checksum and stop: the start symbol followed by data symbols.
      def values
        @values ||=
          if @text.match?(DIGITS) && @text.length.even?
            [START_C, *@text.scan(/\d\d/).map(&:to_i)]
          else
            [START_B, *@text.each_char.map { |char| char.ord - 32 }]
          end
      end

      def checksum
        values.each_with_index.sum { |value, index| value * [index, 1].max } % CHECKSUM_MODULO
      end

      private

      def expand(pattern)
        pattern.each_char.with_index.flat_map { |width, index| [index.even? ? 1 : 0] * width.to_i }
      end
    end
  end
end
