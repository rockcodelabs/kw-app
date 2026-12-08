# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Adds a country that is not in the fixed catalog list (name and two letter code) and puts it on the book.
      # A name that already exists (built in or added before, ignoring case) is not created twice: the existing
      # country is added to the book.
      class AddCountry
        include Dry::Monads[:result, :do]

        # @return [Dry::Monads::Result] Success(country name) or Failure(Array of Polish messages)
        def call(item:, name:, code:)
          country = yield find_or_create(name.to_s.squish, code)
          yield add_to_item(item, country)
          Success(country)
        rescue ActiveRecord::RecordNotUnique
          Failure(['Taki kraj lub kod już istnieje'])
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def find_or_create(name, code)
          existing = Catalog.countries.find { |known| known.casecmp?(name) }
          return Success(existing) if existing

          record = CountryRecord.new(name: name, code: code)
          return Failure(record.errors.full_messages) unless record.save

          Success(record.name)
        end

        def add_to_item(item, country)
          result = UpdateCountries.new.call(item: item, add: [country])
          result.success? ? Success(item) : Failure(['Nie udało się zapisać kraju'])
        end
      end
    end
  end
end
