# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Puts a guide on a shelf (region) or takes it off. Only guides have a shelf. The shelf only suggests
      # countries on the book screen, so the book's countries are never touched here.
      class UpdateRegion
        include Dry::Monads[:result, :do]

        # region_id: id of a Library::RegionRecord (Integer or String); blank takes the guide off its shelf.
        # Written with update_columns, like UpdateCountries, so a legacy item that no longer passes the catalog
        # validations can still be shelved. Idempotent.
        def call(item:, region_id:)
          return Failure(:not_a_guide) unless item.guide?

          region = yield find_region(region_id)
          if item.region_id != region&.id
            item.update_columns(region_id: region&.id, updated_at: Time.current)
            item.association(:shelf).reset
          end

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def find_region(region_id)
          return Success(nil) if region_id.to_s.strip.empty?

          region = RegionRecord.find_by(id: region_id.to_s.strip)
          region ? Success(region) : Failure(:unknown_region)
        end
      end
    end
  end
end
