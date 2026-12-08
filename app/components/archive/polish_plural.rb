# frozen_string_literal: true

module Archive
  # Polish plural forms: 1 strona, 2-4 strony (but 12-14 stron), 5+ stron.
  module PolishPlural
    module_function

    def call(count, one, few, many)
      return one if count == 1
      return few if (2..4).cover?(count % 10) && !(12..14).cover?(count % 100)

      many
    end
  end
end
