# frozen_string_literal: true

module Archive
  module Operation
    # Suggests the contractors and members a name (read from a scan, or typed) may belong to, so the person can link
    # the document with one tap. The name is compared word by word (Archive::NameMatcher), a NIP finds the
    # contractor exactly. Nothing is linked here.
    #
    # Success(contractors: [...], members: [...]), best match first; empty lists when nothing fits.
    class MatchCounterparty
      include Dry::Monads[:result]

      MIN_SCORE = 0.5
      DEFAULT_LIMIT = 5
      CANDIDATE_LIMIT = 300
      NIP_LENGTH = 10

      def call(name: nil, nip: nil, limit: DEFAULT_LIMIT)
        tokens = NameMatcher.tokens(name)
        contractors = (contractors_by_nip(nip) + contractors_by_name(tokens)).uniq.first(limit)
        Success(contractors: contractors, members: members_by_name(tokens).first(limit))
      end

      private

      def contractors_by_nip(nip)
        digits = nip.to_s.gsub(/\D/, '')
        return [] unless digits.size == NIP_LENGTH

        Settlement::ContractorRecord.where("regexp_replace(contractors.nip, '\\D', '', 'g') = ?", digits).to_a
      end

      def contractors_by_name(tokens)
        return [] if tokens.empty?

        candidates = Settlement::ContractorRecord.where(*match_any(%w[contractors.name], tokens)).limit(CANDIDATE_LIMIT)
        rank(candidates, tokens) { |contractor| NameMatcher.tokens(contractor.name) }
      end

      def members_by_name(tokens)
        return [] if tokens.empty?

        candidates = Db::User.where(*match_any(%w[users.first_name users.last_name], tokens)).limit(CANDIDATE_LIMIT)
        rank(candidates, tokens) { |user| NameMatcher.tokens("#{user.first_name} #{user.last_name}") }
      end

      # Candidates found by the start of any word (diacritics and case ignored), ranked in Ruby by the real score.
      def rank(candidates, tokens)
        scored = candidates.map { |record| [record, NameMatcher.score(tokens, yield(record))] }
        scored.select { |_, score| score >= MIN_SCORE }.sort_by { |record, score| [-score, record.id] }.map(&:first)
      end

      def match_any(columns, tokens)
        clauses = tokens.map { "(#{columns.map { |column| "unaccent(#{column}) ILIKE unaccent(?)" }.join(' OR ')})" }
        binds = tokens.flat_map { |token| [like_start(token)] * columns.size }
        [clauses.join(' OR '), *binds]
      end

      def like_start(token)
        "%#{ActiveRecord::Base.sanitize_sql_like(token[0, 4])}%"
      end
    end
  end
end
