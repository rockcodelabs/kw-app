# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Start
        include Dry::Monads[:result, :do]

        def call(name:)
          yield ensure_no_current_inventory
          inventory = yield persist(name)

          Success(inventory)
        rescue ActiveRecord::RecordNotUnique
          current = Library::InventoryRecord.current
          current ? Failure([:already_in_progress, current]) : Failure([:database_error])
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def ensure_no_current_inventory
          current = Library::InventoryRecord.current
          current ? Failure([:already_in_progress, current]) : Success()
        end

        def persist(name)
          inventory = Library::InventoryRecord.new(name: name)
          inventory.save ? Success(inventory) : Failure([:invalid, inventory])
        end
      end
    end
  end
end
