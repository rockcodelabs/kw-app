# frozen_string_literal: true

module Archive
  # The archive list: the search box and the filters (docs/DOCUMENT_ARCHIVE_PLAN.md, decision 11).
  #
  #   Archive::Search.new(scope).call(q: 'dzielo', kind: 'agreement', year: '2026', unlinked: '1')
  #
  # `scope` is what the person may see (for example `accessible_by(current_ability)`, or the trash). Every word of
  # `q` must match one of the fields, ignoring case and Polish diacritics (Postgres `unaccent`). Unknown or invalid
  # filter values are ignored. Newest document date first, documents without a date last.
  class Search
    MAX_QUERY_LENGTH = 200
    MAX_WORDS = 8
    FIELDS = %w[
      archive_documents.title archive_documents.counterparty_name archive_documents.author
      archive_documents.internal_number archive_documents.external_number
      contractors.name contractors.contact_name users.first_name users.last_name
    ].freeze
    MATCH_ANY_FIELD = FIELDS.map { |field| "unaccent(#{field}) ILIKE unaccent(:pattern)" }.join(' OR ')
    ORDER = 'archive_documents.document_date DESC NULLS LAST, archive_documents.created_at DESC, ' \
            'archive_documents.id DESC'
    KNOWN_PARAMS = %w[q kind year contractor_id user_id unlinked].freeze
    YEARS = (1900..2100)
    TRUE_VALUES = %w[1 true on yes].freeze

    YEAR_SQL = Arel.sql('EXTRACT(YEAR FROM archive_documents.document_date)::int')

    # The years that have documents in the scope, newest first (for the year filter).
    def self.available_years(scope)
      scope.where.not(document_date: nil).distinct.pluck(YEAR_SQL).sort.reverse
    end

    def initialize(scope = Archive::DocumentRecord.active)
      @scope = scope
    end

    def call(params)
      input = clean(params)
      relation = @scope.left_joins(:contractor, :member).preload(:contractor, :member, :pages)
      relation = filter(match_words(relation, input['q']), input)
      relation = relation.unlinked if TRUE_VALUES.include?(input['unlinked'].to_s.downcase)
      relation.order(Arel.sql(ORDER))
    end

    private

    def filter(relation, input)
      relation = filter_by_kind(relation, input['kind'])
      relation = filter_by_year(relation, input['year'])
      filter_by_ids(relation, input)
    end

    # Only the known keys with plain values (a nested hash from the URL is dropped).
    def clean(params)
      hash = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h
      hash.stringify_keys.slice(*KNOWN_PARAMS).select { |_, value| value.is_a?(String) || value.is_a?(Integer) }
    end

    def match_words(relation, query)
      words = query.to_s.strip[0, MAX_QUERY_LENGTH].split(/\s+/).first(MAX_WORDS)
      words.reduce(relation) do |scope, word|
        scope.where(MATCH_ANY_FIELD, pattern: "%#{ActiveRecord::Base.sanitize_sql_like(word)}%")
      end
    end

    def filter_by_kind(relation, kind)
      Archive::DocumentRecord.kinds.key?(kind.to_s) ? relation.where(kind: kind) : relation
    end

    def filter_by_year(relation, year)
      year = Integer(year.to_s, 10, exception: false)
      return relation unless year && YEARS.cover?(year)

      relation.where(document_date: Date.new(year, 1, 1)..Date.new(year, 12, 31))
    end

    def filter_by_ids(relation, input)
      %w[contractor_id user_id].reduce(relation) do |scope, key|
        id = Integer(input[key].to_s, 10, exception: false)
        id ? scope.where(key => id) : scope
      end
    end
  end
end
