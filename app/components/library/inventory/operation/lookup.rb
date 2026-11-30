# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class Lookup
        include Dry::Monads[:result, :do]

        def call(number:, selected_item_id: nil)
          parsed_number = Integer(number, exception: false)
          return Failure([:unknown_number, number]) unless parsed_number

          candidates = Library::ItemRecord.where(item_id: parsed_number).order(:id).to_a
          return Failure([:unknown_number, parsed_number]) if candidates.empty?

          select_candidate(candidates, selected_item_id)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def select_candidate(candidates, selected_item_id)
          if selected_item_id.present?
            selected = candidates.find { |candidate| candidate.id.to_s == selected_item_id.to_s }
            return selected ? Success(selected) : Failure([:invalid_selection, candidates])
          end

          return Failure([:ambiguous_number, candidates]) if candidates.many?

          Success(candidates.first)
        end
      end
    end
  end
end
