# frozen_string_literal: true

module Library
  module Inventory
    # The one rule for a publication year typed by a person or suggested by the AI: a whole year 1..9999,
    # stored as a `publishment_at` date (only the year is meaningful).
    module PublicationYear
      extend Dry::Monads[:result]

      INVALID = ['Wpisz prawidłowy rok wydania.'].freeze

      module_function

      # @param item [Library::ItemRecord] its stored date is kept when it already has that year
      # @param input [String, Integer, nil] blank means "no year"
      # @return [Dry::Monads::Result] Success(Date or nil) or Failure(['message'])
      def date(item, input)
        return Success(nil) if input.blank?

        year = Integer(input.to_s, 10, exception: false)
        return Failure(INVALID) unless year&.between?(1, 9999)

        Success(item.publishment_at&.year == year ? item.publishment_at : Date.new(year))
      end
    end
  end
end
