# frozen_string_literal: true

module Archive
  module Guess
    # Valid NIP numbers in the text. Ten digits are not enough (phone numbers, accounts, dates), so only numbers with a
    # correct check digit count.
    module Nips
      # Ten digits, written plainly or in groups with spaces or dashes, that are not part of a longer run of digits.
      CANDIDATE = /(?<!\d)(?<!\d[- ])(?:PL\s?)?(?<nip>(?:\d[- ]?){9}\d)(?![- ]?\d)/
      WEIGHTS = [6, 5, 7, 2, 3, 4, 5, 6, 7].freeze
      LIMIT = 4

      module_function

      def call(text)
        numbers = text.to_s.scan(CANDIDATE).flatten.map { |nip| nip.delete('^0-9') }
        numbers.uniq.select { |nip| valid?(nip) }.first(LIMIT)
      end

      def valid?(nip)
        digits = nip.chars.map(&:to_i)
        sum = digits.first(9).zip(WEIGHTS).sum { |digit, weight| digit * weight } % 11
        sum != 10 && sum == digits.last
      end
    end
  end
end
