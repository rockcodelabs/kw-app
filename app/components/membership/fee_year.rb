# frozen_string_literal: true

module Membership
  # The year a new member's first fee is paid for. A fee for year N is valid 1.01 - 31.12 of year N, the candidate
  # chooses between the current and the next year.
  module FeeYear
    module_function

    def options(today: Date.current)
      [today.year, today.year + 1]
    end

    # Blank, past or too distant values fall back to the nearest allowed year.
    def resolve(value, today: Date.current)
      year = value.to_i
      year = today.year if year < today.year
      [year, today.year + 1].min
    end
  end
end
