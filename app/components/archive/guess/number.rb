# frozen_string_literal: true

module Archive
  module Guess
    # The number printed on the document, which becomes the external number: "nr UM/12/2026" on an agreement, or the
    # case number (znak sprawy) an office prints at the top of a letter, "BPiNW.1431.72.2026.PJ". Order of trust: a
    # "znak" label, a "nr" label, a case number in the first lines.
    module Number
      STRONG_LABEL = /\b(?:znak(?:\s+sprawy)?|sygnatura)[\s.:]*(?<token>[^\s,;()]+)/i
      WEAK_LABEL = /\b(?:numer|nr)[\s.:]*(?<token>[^\s,;()]+)/i
      CASE_NUMBER = /\A[[:upper:]][[:alnum:]]*(?:[.-][[:alnum:]]+){2,}\z/
      DATE_LIKE = %r{\A\d{1,2}[./-]\d{1,2}[./-]\d{4}\z}
      # A resolution is numbered number/month/year ("03/03/2025"): after a label that is a number, not a date.
      RESOLUTION_NUMBER = %r{\A\d{1,3}/\d{1,2}/\d{4}\z}
      TOP_LINES = 12
      LENGTH = (3..40)

      module_function

      def call(text)
        text = text.to_s
        labelled(text, STRONG_LABEL) || labelled(text, WEAK_LABEL) || at_the_top(text)
      end

      # Whether a token looks like a document number rather than a house number, a phone number, a date or a NIP:
      # it has a digit and a letter or a slash.
      def valid?(token)
        return false unless LENGTH.cover?(token.length) && token.match?(/\d/)
        return false if token.match?(DATE_LIKE)

        token.match?(/[[:alpha:]]/) || token.include?('/')
      end

      def labelled(text, pattern)
        text.to_enum(:scan, pattern).map { clean(Regexp.last_match[:token]) }
            .find { |token| valid?(token) || token.match?(RESOLUTION_NUMBER) }
      end

      def at_the_top(text)
        tokens = text.lines.first(TOP_LINES).flat_map(&:split).map { |token| clean(token) }
        tokens.find { |token| token.match?(CASE_NUMBER) && valid?(token) }
      end

      def clean(token)
        token.sub(/\A[:;(]+/, '').sub(/[.,;:)]+\z/, '')
      end
    end
  end
end
