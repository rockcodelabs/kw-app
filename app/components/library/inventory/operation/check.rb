# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Check
        include Dry::Monads[:result, :do]

        def initialize(lookup: Lookup.new, update_label: UpdateLabel.new)
          @lookup = lookup
          @update_label = update_label
        end

        def call(number:, inventory: nil, selected_item_id: nil, note: nil, label_status: nil, flag_needed: nil, country: nil)
          inventory = yield open_inventory(inventory)
          yield validate_label_status(label_status)
          countries = yield validate_countries(country)
          item = yield lookup.call(number: number, selected_item_id: selected_item_id)
          yield persist_check(inventory, item, note)
          yield update_label.call(item: item, label_status: label_status, flag_needed: flag_needed, country: countries)

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        attr_reader :lookup, :update_label

        def validate_label_status(label_status)
          return Success() if label_status.blank? || ItemRecord.label_statuses.key?(label_status.to_s)

          Failure(:invalid_label_status)
        end

        # `country` is a String or an Array (from `country[]`); an unknown name rejects the check before any write.
        def validate_countries(country)
          countries = UpdateLabel.normalize_countries(country)
          return Failure(:invalid_country) unless (countries - Catalog::COUNTRIES).empty?

          Success(countries)
        end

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
