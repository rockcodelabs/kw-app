# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Finds numbered catalog items by title, original title or author name for books that have lost their label.
      class SearchTitle
        include Dry::Monads[:result]

        MIN_LENGTH = 2
        LIMIT = 10

        def call(query:)
          text = query.to_s.squish
          return Failure(:too_short) if text.length < MIN_LENGTH

          pattern = "%#{ActiveRecord::Base.sanitize_sql_like(text)}%"
          items = ItemRecord.where.not(item_id: nil).where(<<~SQL.squish, pattern: pattern)
            library_items.title ILIKE :pattern OR library_items.original_title ILIKE :pattern
            OR library_items.id IN (
              SELECT item_authors.item_id FROM library_item_authors item_authors
              JOIN library_authors authors ON authors.id = item_authors.author_id
              WHERE authors.name ILIKE :pattern
            )
          SQL

          Success(items.order(:title, :item_id, :id).limit(LIMIT).to_a)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end
      end
    end
  end
end
