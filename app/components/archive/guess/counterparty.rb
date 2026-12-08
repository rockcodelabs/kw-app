# frozen_string_literal: true

module Archive
  module Guess
    # The name of the other side, as written on the document (it becomes the "name from the document" hint, and
    # Archive::Operation::MatchCounterparty then looks for the contractor or member):
    # - letter: the sender, read from the letterhead (the first lines up to the address);
    # - agreement: the other party named after "pomiędzy ... a ...".
    # The club itself is never the other side.
    module Counterparty
      TOP_LINES = 8
      BLOCK_LINES = 3
      MAX_LENGTH = 120
      NOISE_CHARACTERS = /[*|_~^<>=#@\\]/
      NOT_A_LETTERHEAD = /\d|\b(?:ul\.|tel\b|e-?mail|www\.|fax)|[,:]\z|\Aszanown/i
      PARTIES = /(?:pomiędzy|pomiedzy|między)\s+(?<first>[^,\n]{3,120})/i
      SECOND_PARTY = /(?:,|\n)\s*a\s+(?<second>[^,\n]{3,120})/
      LEADING_TITLE = /\A(?:Pan(?:em|ią|i)?)\s+/
      PARTY_DETAILS = /\s+(?:z\s+siedzibą|zam\.|zamieszka\p{L}*|zwan\p{L}*|NIP|REGON|PESEL)\b.*/i
      OWN_NAME_WORDS = %w[wysokogorski krakow].freeze

      module_function

      def call(text, kind:)
        text = text.to_s
        name = case kind
               when 'agreement' then other_party(text)
               when 'letter' then sender(text) # only when sure it is a letter: arbitrary first lines are not a name
               end
        name unless name.nil? || own?(name)
      end

      # --- letter -------------------------------------------------------------------------------------------------

      def sender(text)
        block = letterhead(text)
        block.shift if block.size >= BLOCK_LINES && block.first.split.size == 1 # a logo word above the name
        tidy(block.join(' '))
      end

      def letterhead(text)
        lines = text.lines.map(&:strip).reject(&:empty?).first(TOP_LINES).reject { |line| noise?(line) }
        lines.take_while { |line| !line.match?(NOT_A_LETTERHEAD) }.first(BLOCK_LINES)
      end

      # Marks OCR makes of a logo or a rule, and lines that are mostly not letters.
      def noise?(line)
        letters = line.scan(/[[:alpha:]]/).size
        line.match?(NOISE_CHARACTERS) || letters < 3 || letters.fdiv(line.size) < 0.6
      end

      # --- agreement ----------------------------------------------------------------------------------------------

      def other_party(text)
        parties = parties_in(text).map { |party| tidy(party.sub(LEADING_TITLE, '').sub(PARTY_DETAILS, '')) }
        parties.compact.reject { |party| own?(party) }.first
      end

      def parties_in(text)
        first = text[PARTIES, :first]
        return [] unless first

        together, apart = first.split(/\s+(?:a|oraz)\s+/, 2)
        [together, apart || text[SECOND_PARTY, :second]]
      end

      # --- both ---------------------------------------------------------------------------------------------------

      # One name on one line, in normal capitals (a letterhead in capitals becomes "Urząd gminy krzemieniewo").
      def tidy(name)
        name = name.to_s.squeeze(' ').strip[0, MAX_LENGTH]
        return if name.empty?

        name.scan(/[[:alpha:]]/).all? { |letter| letter == letter.upcase } ? name.downcase.capitalize : name
      end

      def own?(name)
        words = Archive::NameMatcher.tokens(name)
        OWN_NAME_WORDS.all? { |own| words.any? { |word| Archive::NameMatcher.same_word?(word, own) } }
      end
    end
  end
end
