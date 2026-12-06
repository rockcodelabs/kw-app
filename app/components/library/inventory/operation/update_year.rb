# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Saves the publication year typed on the book screen (the "Rok wydania" card, shown while it is missing).
      class UpdateYear
        include Dry::Monads[:result, :do]

        # Written with update_columns, like UpdateCountries, so a legacy item that no longer passes the
        # catalog validations can still get its year. A blank year is refused (it would not be an update).
        def call(item:, year:)
          return Failure(:invalid_year) if year.to_s.strip.empty?

          date = PublicationYear.date(item, year)
          return Failure(:invalid_year) if date.failure?

          item.update_columns(publishment_at: date.value!, updated_at: Time.current)
          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end
      end
    end
  end
end
