# frozen_string_literal: true

module Library
  module Regions
    module Operation
      # Deletes a region (with its countries) unless a book is still on its shelf.
      class Destroy
        include Dry::Monads[:result, :do]

        # @return Success(region) or Failure(:in_use)
        def call(region:)
          return Failure(:in_use) if region.items.exists?

          region.items.reset # the restrict check must read the database, not a stale in-memory list
          region.destroy ? Success(region) : Failure(:in_use)
        rescue ActiveRecord::InvalidForeignKey
          Failure(:in_use)
        end
      end
    end
  end
end
