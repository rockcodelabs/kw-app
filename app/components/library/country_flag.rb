# frozen_string_literal: true

module Library
  # Flag emoji for <option> texts of the member country filter (an <option> cannot hold the flag-icon span).
  module CountryFlag
    REGIONAL_INDICATOR_OFFSET = 0x1F1E6 - 'A'.ord

    module_function

    # @param name [String] Polish catalog country name
    # @return [String, nil] two regional indicator letters, e.g. the flag of Poland for "Polska"
    def emoji(name)
      code = Library::Label::Flags.code(name)
      return unless code

      code.each_char.map { |letter| (letter.ord + REGIONAL_INDICATOR_OFFSET).chr(Encoding::UTF_8) }.join
    end

    def option_label(name, count)
      [emoji(name), name].compact.join(' ') + " (#{count})"
    end
  end
end
