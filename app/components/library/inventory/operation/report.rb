# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Report
        include Dry::Monads[:result, :do]

        def call(inventory: nil)
          inventory = yield find_inventory(inventory)
          cutoff = inventory.closed_at || Time.current
          items = Library::ItemRecord.where('created_at <= ?', cutoff)
          checked_ids = inventory.checks.where(item_id: items.select(:id)).select(:item_id)
          found = items.where(id: checked_ids)
          unchecked = items.where.not(id: checked_ids)
          lent_out = unchecked.joins(:library_item_reservations)
                              .where(library_item_reservations: { back_at: nil })
                              .distinct
          missing = unchecked.where.not(id: lent_out.select(:id))

          Success(
            inventory: inventory,
            found: ordered(found),
            lent_out: ordered(lent_out),
            missing: ordered(missing),
            duplicates: ordered(duplicates(items)),
            added: ordered(items.where(created_at: inventory.started_at..cutoff))
          )
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def find_inventory(inventory)
          inventory ||= Library::InventoryRecord.current
          inventory ? Success(inventory) : Failure([:no_inventory])
        end

        def duplicates(items)
          duplicated_numbers = items.where.not(item_id: nil)
                                    .group(:item_id)
                                    .having('COUNT(*) > 1')
                                    .select(:item_id)
          items.where(item_id: duplicated_numbers)
        end

        def ordered(scope)
          scope.order(:item_id, :id).to_a
        end
      end
    end
  end
end
