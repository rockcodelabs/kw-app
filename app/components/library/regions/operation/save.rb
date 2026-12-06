# frozen_string_literal: true

module Library
  module Regions
    module Operation
      # Creates or edits a region (a shelf) with its countries, in one transaction.
      class Save
        include Dry::Monads[:result, :do]

        # attributes: :name, :shelf_number and :countries (names, blanks ignored); a missing :countries key
        # leaves the countries as they are. region: the record to edit, a new one when nil.
        # @return Success(region) or Failure([:invalid, region]) where region carries the errors
        def call(attributes:, region: nil)
          region ||= RegionRecord.new
          attributes = attributes.to_h.symbolize_keys
          region.assign_attributes(attributes.slice(:name, :shelf_number))
          region.countries = attributes[:countries] if attributes.key?(:countries)

          region.save ? Success(region) : Failure([:invalid, region])
        rescue ActiveRecord::RecordNotUnique
          region.errors.add(:base, 'Ktoś właśnie zmienił regiony lub kraje. Spróbuj jeszcze raz.')
          Failure([:invalid, region])
        end
      end
    end
  end
end
