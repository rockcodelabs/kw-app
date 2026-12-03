# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # Records what the librarian found about a book's label and what still has to be printed.
      class UpdateLabel
        include Dry::Monads[:result, :do]

        PRINTED = %w[label flag].freeze

        # label_status: 'present' | 'needed' | 'unknown'; flag_needed: truthy/falsy (nil leaves it unchanged);
        # printed: 'label' (label stuck on) or 'flag' (flag printed), both clear the matching print request;
        # country: a Library::Catalog country that is added to the book (the flag label shows it).
        def call(item:, label_status: nil, flag_needed: nil, printed: nil, country: nil)
          changes = yield build_changes(item, label_status, flag_needed, printed, country)
          item.update_columns(changes.merge(updated_at: Time.current)) if changes.any?

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        private

        def build_changes(item, label_status, flag_needed, printed, country)
          changes = {}
          if country.present?
            return Failure(:invalid_country) unless Catalog::COUNTRIES.include?(country.to_s)

            changes[:countries] = (item.countries + [country.to_s]).uniq
          end
          if label_status.present?
            return Failure(:invalid_label_status) unless ItemRecord.label_statuses.key?(label_status.to_s)

            changes[:label_status] = ItemRecord.label_statuses.fetch(label_status.to_s)
          end
          changes[:flag_needed] = ActiveModel::Type::Boolean.new.cast(flag_needed) unless flag_needed.nil?

          if printed.present?
            return Failure(:invalid_printed) unless PRINTED.include?(printed.to_s)

            if printed.to_s == 'label'
              changes.merge!(label_printed_at: Time.current, label_status: ItemRecord.label_statuses.fetch('present'))
            else
              changes[:flag_needed] = false
            end
          end

          Success(changes)
        end
      end
    end
  end
end
