# frozen_string_literal: true

module Archive
  module Guess
    # The date of the document in its text (docs/DOCUMENT_ARCHIVE_PLAN.md decision 4): "Kraków, 12.03.2026 r." or
    # "Leszno, dnia 29 kwietnia 2026 roku". A letter also mentions other dates (the letter it answers, a law, a
    # deadline), so every date is scored: near the top and standing after a place counts for, "z dnia ...", "do dnia
    # ..." and "w terminie" count against.
    module Dates
      MONTHS = {
        'stycznia' => 1, 'lutego' => 2, 'marca' => 3, 'kwietnia' => 4, 'maja' => 5, 'czerwca' => 6, 'lipca' => 7,
        'sierpnia' => 8, 'wrzesnia' => 9, 'pazdziernika' => 10, 'listopada' => 11, 'grudnia' => 12
      }.freeze
      # Not inside a longer number: a case number such as BPiNW.1431.72.2026.PJ is not a date.
      NUMERIC = %r{(?<![\d./-])(?<day>\d{1,2})\s?[./-]\s?(?<month>\d{1,2})\s?[./-]\s?(?<year>\d{4})(?!\d)}
      WRITTEN = /(?<!\d)(?<day>\d{1,2})\s+(?<month>[[:alpha:]]+)\s+(?<year>\d{4})(?!\d)/
      PLACE_BEFORE = /[[:alpha:]]+,\s*(?:dnia\s+)?\z/
      REFERENCE_BEFORE = /(?:\b(?:z|do|od)\s+dn(?:ia|\.)|\bw\s+dniu|\bterminie\b[^.]*|\bnie\s+później)\s*\z/i
      # "Numer: 03/03/2025" on a resolution is a number that looks like a date, never the date of the document.
      NUMBER_BEFORE = /(?<![[:alpha:]])(?:numer|nr)[\s.:]*\z/i
      BEFORE_LENGTH = 40
      TOP_SCORE = 100
      LINE_PENALTY = 3
      PLACE_BONUS = 40
      REFERENCE_PENALTY = 60

      Candidate = Struct.new(:date, :score, :place)

      module_function

      def call(text)
        candidates = text.to_s.lines.each_with_index.flat_map { |line, index| candidates_in(line, index) }
        best = candidates.select { |candidate| candidate.score >= 0 || candidate.place }
                         .max_by.with_index { |candidate, order| [candidate.score, -order] }
        best&.date
      end

      def candidates_in(line, index)
        [NUMERIC, WRITTEN].flat_map do |pattern|
          line.to_enum(:scan, pattern).map { Regexp.last_match }.filter_map { |match| candidate(match, line, index) }
        end
      end

      def candidate(match, line, index)
        date = to_date(match)
        return unless date

        before = line[0...match.begin(0)].to_s.last(BEFORE_LENGTH)
        return if before.match?(NUMBER_BEFORE)

        place = before.match?(PLACE_BEFORE)
        score = TOP_SCORE - (index * LINE_PENALTY) + (place ? PLACE_BONUS : 0)
        score -= REFERENCE_PENALTY if before.match?(REFERENCE_BEFORE)
        Candidate.new(date, score, place)
      end

      def to_date(match)
        month = month_number(match[:month])
        year = match[:year].to_i
        return unless month && Date.valid_date?(year, month, match[:day].to_i)

        date = Date.new(year, month, match[:day].to_i)
        date if date.between?(Archive::DocumentContract::EARLIEST_DATE, Date.current + 1.year)
      end

      def month_number(text)
        return text.to_i if text.match?(/\A\d+\z/)

        MONTHS[ActiveSupport::Inflector.transliterate(text).downcase]
      end
    end
  end
end
