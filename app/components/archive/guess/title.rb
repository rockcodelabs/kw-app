# frozen_string_literal: true

module Archive
  module Guess
    # A title for the document, only when the text names one:
    # - agreement: its heading ("UMOWA O DZIEŁO nr UM/12/2026" -> "Umowa o dzieło"), without the number it carries;
    # - letter: the subject after "Dotyczy:", or "Pismo w sprawie ..." from "w sprawie ...".
    module Title
      TOP_LINES = 12
      MAX_LENGTH = 120
      HEADING = /\A(?:umowa|aneks|porozumienie|kontrakt)\b/i
      TRAILING_NUMBER = /\s+nr\s*(?<token>\S+)\s*\z/i
      SUBJECT_LINE = /^\s*(?:dotyczy|temat|przedmiot)\s*:\s*(?<subject>.+)$/i
      IN_THE_MATTER = /\bw\s+sprawie\s+(?<subject>.{5,400}?)(?=\s+informuj|\s+uprzejmie|\s+prosz|[.;]\s|[.;]\z)/i
      SEARCHED = 2_000

      module_function

      def call(text, kind:)
        case kind
        when 'agreement' then heading_title(text.to_s)
        when 'letter' then subject_title(text.to_s)
        end
      end

      def heading_title(text)
        line = text.lines.map(&:strip).reject(&:empty?).first(TOP_LINES).find { |candidate| candidate.match?(HEADING) }
        return unless line

        sentence_case(without_number(line)).strip[0, MAX_LENGTH].presence
      end

      # "UMOWA O DZIEŁO nr UM/12/2026" -> "UMOWA O DZIEŁO"; "ANEKS nr 1" keeps its number (not a document number).
      def without_number(line)
        match = line.match(TRAILING_NUMBER)
        token = match && match[:token].sub(/[.,;:]+\z/, '')
        token && Archive::Guess::Number.valid?(token) ? line.sub(TRAILING_NUMBER, '') : line
      end

      # A heading in capitals becomes "Umowa o dzieło"; a heading that starts with a capitalised word is left alone.
      def sentence_case(line)
        letters = line.scan(/[[:alpha:]]/)
        return line.downcase.capitalize if letters.all? { |letter| letter == letter.upcase }

        first, rest = line.split(' ', 2)
        first == first.upcase ? [first.downcase.capitalize, rest].compact.join(' ') : line
      end

      def subject_title(text)
        text = text.slice(0, SEARCHED)
        subject = text[SUBJECT_LINE, :subject]&.strip
        return subject.sub(/\A./, &:upcase)[0, MAX_LENGTH] if subject.present?

        matter = text.gsub(/\s+/, ' ').match(IN_THE_MATTER)
        cut("Pismo w sprawie #{matter[:subject].strip}") if matter
      end

      # At most MAX_LENGTH characters, never in the middle of a word.
      def cut(text)
        return text if text.length <= MAX_LENGTH

        text[0, MAX_LENGTH + 1].sub(/\s+\S*\z/, '').rstrip
      end
    end
  end
end
