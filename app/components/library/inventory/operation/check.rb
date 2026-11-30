# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Check
        include Dry::Monads[:result, :do]

        def initialize(lookup: Lookup.new)
          @lookup = lookup
        end

        def call(number:, inventory: nil, selected_item_id: nil, note: nil)
          inventory = yield open_inventory(inventory)
          item = yield lookup.call(number: number, selected_item_id: selected_item_id)
          yield persist_check(inventory, item, note)

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        attr_reader :lookup

        def open_inventory(inventory)
          inventory ||= Library::InventoryRecord.current
          return Failure([:no_inventory]) unless inventory
          return Failure([:inventory_closed, inventory]) if inventory.closed?

          Success(inventory)
        end


        def persist_check(inventory, item, note)
          check = Library::InventoryCheckRecord.find_or_initialize_by(inventory: inventory, item: item)
          check.note = note if note.present?
          return Failure([:invalid, check]) unless check.save

          Success(check)
        rescue ActiveRecord::RecordNotUnique
          Success(Library::InventoryCheckRecord.find_by!(inventory: inventory, item: item))
        end
      end
    end
  end
end
