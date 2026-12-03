# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Adds and removes countries of a book (the country label shows their codes).
      class UpdateCountries
        include Dry::Monads[:result, :do]

        # add / remove: a Library::Catalog country name or an Array of them (from `country[]`).
        # One unknown name in `add` rejects the whole call, nothing is written. Names in `remove` that the book
        # does not have are ignored. Idempotent, never duplicates a country.
        def call(item:, add: [], remove: [])
          to_add = self.class.normalize(add)
          to_remove = self.class.normalize(remove)
          return Failure(:invalid_country) unless (to_add - Catalog::COUNTRIES).empty?

          countries = ((item.countries - to_remove) + to_add).uniq
          item.update_columns(countries: countries, updated_at: Time.current) if countries != item.countries

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        # A String or an Array (`country[]` with a blank option sends "") as a list of distinct names.
        def self.normalize(value)
          Array(value).map { |name| name.to_s.strip }.compact_blank.uniq
        end
      end
    end
  end
end
