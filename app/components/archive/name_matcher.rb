# frozen_string_literal: true

module Archive
  # Compares names the way Polish documents write them: case, diacritics and endings do not matter
  # ("Urząd Miasta Leszna" ~ "Urząd Miasta Leszno", "Żółcińskiego" ~ "Żółciński"), generic words such as
  # "Urząd Miasta", "Fundacja" or "Sp. z o.o." are ignored so only the distinguishing words decide.
  module NameMatcher
    STOP_WORDS = %w[
      urzad miasta miasto gminy gmina powiatu powiat starostwo fundacja stowarzyszenie spolka spolki akcyjna
      sp zoo oo sa pan pani oraz ulica nr
    ].freeze
    MIN_INEXACT_LENGTH = 4
    QUERY_WEIGHT = 0.6

    class << self
      # The distinguishing words of a name: lowercase, without diacritics, no generic words, no repeats.
      def tokens(text)
        ActiveSupport::Inflector.transliterate(text.to_s).downcase.scan(/[a-z0-9]+/)
                                .reject { |word| STOP_WORDS.include?(word) || (word.size < 3 && word.match?(/\D/)) }
                                .uniq
      end

      # Equal words, or the same word in another Polish form: both at least 4 letters long and they differ at most
      # in the last letter of the shorter one (leszna/leszno, krakowa/krakow, zolcinskiego/zolcinski).
      def same_word?(first, second)
        return true if first == second

        shorter = [first.size, second.size].min
        return false if shorter < MIN_INEXACT_LENGTH

        common_prefix(first, second) >= shorter - 1
      end

      # 0.0 .. 1.0: how much of the query (weighted 0.6) and of the candidate (0.4) is covered by matching words.
      # Every candidate word can be matched once.
      def score(query_tokens, candidate_tokens)
        return 0.0 if query_tokens.empty? || candidate_tokens.empty?

        matched = matched_count(query_tokens, candidate_tokens)
        return 0.0 if matched.zero?

        (QUERY_WEIGHT * matched / query_tokens.size) + ((1 - QUERY_WEIGHT) * matched / candidate_tokens.size)
      end

      private

      def matched_count(query_tokens, candidate_tokens)
        available = candidate_tokens.dup
        query_tokens.count do |word|
          index = available.index { |candidate| same_word?(word, candidate) }
          available.delete_at(index) unless index.nil?
          !index.nil?
        end
      end

      def common_prefix(first, second)
        first.chars.zip(second.chars).take_while { |a, b| a == b }.size
      end
    end
  end
end
