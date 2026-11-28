# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Check
        include Dry::Monads[:result, :do]

        def call(number:, inventory: nil, selected_item_id: nil, note: nil)
          inventory = yield open_inventory(inventory)
          item = yield find_item(number, selected_item_id)
          yield persist_check(inventory, item, note)

          Success(item)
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

        def find_item(number, selected_item_id)
          parsed_number = Integer(number, exception: false)
          return Failure([:unknown_number, number]) unless parsed_number

          candidates = Library::ItemRecord.where(item_id: parsed_number).order(:id).to_a
          return Failure([:unknown_number, parsed_number]) if candidates.empty?

          select_candidate(candidates, selected_item_id)
        end

        def select_candidate(candidates, selected_item_id)
          if selected_item_id.present?
            selected = candidates.find { |candidate| candidate.id.to_s == selected_item_id.to_s }
            return selected ? Success(selected) : Failure([:invalid_selection, candidates])
          end

          return Failure([:ambiguous_number, candidates]) if candidates.many?

          Success(candidates.first)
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
