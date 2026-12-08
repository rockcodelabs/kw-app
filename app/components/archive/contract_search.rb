# frozen_string_literal: true

module Archive
  # Finds settlement contracts (rozliczenia) for the contracts card of the document screen. It only searches the
  # scope it is given (what the person may read, see Ability), so it can never show a contract the person has no
  # right to see. Every word must match the title, the document number, the contractor or the contract number; a
  # printed number such as "12/2026" matches number 12 of the year 2026.
  class ContractSearch
    LIMIT = 10
    MAX_QUERY_LENGTH = 200
    MAX_WORDS = 8
    PRINTED_NUMBER = %r{\A(\d+)/(\d{4})\z}
    TEXT_FIELDS = %w[contracts.title contracts.document_number contractors.name].freeze
    TEXT_MATCH = (TEXT_FIELDS.map { |field| "unaccent(#{field}) ILIKE unaccent(:pattern)" } +
                  ['CAST(contracts.internal_number AS text) ILIKE :pattern']).join(' OR ')
    NUMBER_MATCH = 'contracts.internal_number = :number AND EXTRACT(YEAR FROM contracts.period_date) = :year'
    ORDER = 'contracts.period_date DESC NULLS LAST, contracts.internal_number DESC NULLS LAST, contracts.id DESC'

    def initialize(scope = Settlement::ContractRecord.all)
      @scope = scope
    end

    def call(query)
      words = query.to_s.strip[0, MAX_QUERY_LENGTH].split(/\s+/).first(MAX_WORDS)
      return Settlement::ContractRecord.none if words.empty?

      words.reduce(candidates) { |scope, word| scope.where(condition_for(word)) }.order(Arel.sql(ORDER)).limit(LIMIT)
    end

    private

    def candidates
      Settlement::ContractRecord.where(id: @scope.select(:id)).left_joins(:contractor).preload(:contractor)
    end

    def condition_for(word)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(word)}%"
      printed = PRINTED_NUMBER.match(word)
      return ActiveRecord::Base.sanitize_sql_array([TEXT_MATCH, { pattern: pattern }]) unless printed

      sql = "(#{TEXT_MATCH}) OR (#{NUMBER_MATCH})"
      ActiveRecord::Base.sanitize_sql_array([sql, { pattern: pattern, number: printed[1].to_i, year: printed[2].to_i }])
    end
  end
end
