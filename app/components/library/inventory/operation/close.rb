# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Close
        include Dry::Monads[:result, :do]

        def call(inventory: nil)
          inventory = yield find_inventory(inventory)
          return Success(inventory) if inventory.closed?

          inventory.with_lock do
            inventory.reload
            inventory.update!(state: :closed, closed_at: Time.current) unless inventory.closed?
          end

          Success(inventory)
        rescue ActiveRecord::RecordInvalid => e
          Failure([:invalid, e.record])
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def find_inventory(inventory)
          inventory ||= Library::InventoryRecord.current
          inventory ? Success(inventory) : Failure([:no_inventory])
        end
      end
    end
  end
end
