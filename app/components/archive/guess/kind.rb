# frozen_string_literal: true

module Archive
  module Guess
    # Agreement (umowa) or letter (pismo)? Counts the signs of each and answers only when one side clearly has more:
    # a heading "UMOWA", "ANEKS" or "POROZUMIENIE" in the first lines and "zawarta pomiędzy" for an agreement; a
    # greeting, "w odpowiedzi na", "uprzejmie informuję", "z poważaniem" for a letter. A letter that merely talks about
    # an agreement does not count as one, because only a heading at the top counts.
    module Kind
      TOP_LINES = 12
      HEADING = /\A(?:umowa|aneks|porozumienie|kontrakt)\b/i
      CONCLUDED = /\bzawart[aąey]\s+(?:w\s+dniu|pomiędzy|pomiedzy|między|w\s)/i
      PARAGRAPH = /§\s*\d/
      LETTER_SIGNS = [
        [/\bszanown\p{L}*/i, 2], [/\bw\s+odpowiedzi\s+na\b/i, 2], [/\buprzejmie\s+(?:informuj|prosz)/i, 1],
        [/\bz\s+poważaniem\b/i, 1], [/\bdotyczy\s*:/i, 1]
      ].freeze

      module_function

      def call(text)
        text = text.to_s
        agreement = agreement_score(text)
        letter = LETTER_SIGNS.sum { |pattern, weight| text.match?(pattern) ? weight : 0 }
        return if agreement == letter

        agreement > letter ? 'agreement' : 'letter'
      end

      def agreement_score(text)
        top = text.lines.map(&:strip).reject(&:empty?).first(TOP_LINES)
        score = top.any? { |line| line.match?(HEADING) } ? 3 : 0
        score += 2 if text.match?(CONCLUDED)
        score + (text.scan(PARAGRAPH).size >= 2 ? 1 : 0)
      end
    end
  end
end
