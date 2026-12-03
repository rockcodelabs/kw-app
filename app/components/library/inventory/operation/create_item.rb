# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class CreateItem
        include Dry::Monads[:result, :do]

        def call(attributes:, inventory: nil)
          inventory = yield open_inventory(inventory)
          item = persist_item_with_check(inventory, attributes)

          Success(item)
        rescue ActiveRecord::RecordInvalid => e
          Failure([:invalid, e.record])
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def open_inventory(inventory)
          inventory ||= Library::InventoryRecord.current
          return Failure([:no_inventory]) unless inventory
          return Failure([:inventory_closed, inventory]) if inventory.closed?

          Success(inventory)
        end

        def persist_item_with_check(inventory, attributes)
          item = nil

          Library::ItemRecord.transaction(requires_new: true) do
            lock_items_table
            item = Library::ItemRecord.new(safe_attributes(attributes))
            item.item_id = Library::ItemRecord.next_number
            item.label_status = :needed
            item.save!
            Library::InventoryCheckRecord.create!(inventory: inventory, item: item)
          end

          item
        end

        def lock_items_table
          Library::ItemRecord.connection.execute('LOCK TABLE library_items IN SHARE ROW EXCLUSIVE MODE')
        end

        def safe_attributes(attributes)
          attributes.to_h.symbolize_keys.except(:id, :item_id, :created_at, :updated_at, :label_status, :flag_needed,
                                                 :label_printed_at)
        end
      end
    end
  end
end
