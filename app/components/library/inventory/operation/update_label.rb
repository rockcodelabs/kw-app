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
        # country: a Library::Catalog country name or an Array of them (from `country[]`), added to the book
        # (the flag label shows the code); one unknown name rejects the whole call, nothing is written.
        # require_country: fail with :country_required when a flag request would be left without any country.
        def call(item:, label_status: nil, flag_needed: nil, printed: nil, country: nil, require_country: false)
          changes = yield build_changes(item, label_status, flag_needed, printed, country, require_country)
          item.update_columns(changes.merge(updated_at: Time.current)) if changes.any?

          Success(item)
        rescue ActiveRecord::ActiveRecordError => e
          Failure([:database_error, e])
        end

        # A String or an Array (`country[]` with a blank option sends "") as a list of distinct names.
        def self.normalize_countries(value)
          Array(value).map(&:to_s).compact_blank.uniq
        end

        private

        def build_changes(item, label_status, flag_needed, printed, country, require_country)
          changes = {}
          new_countries = self.class.normalize_countries(country)
          if new_countries.any?
            return Failure(:invalid_country) unless (new_countries - Catalog::COUNTRIES).empty?

            changes[:countries] = (item.countries + new_countries).uniq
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

          return Failure(:country_required) if require_country && changes[:flag_needed] == true &&
                                               changes.fetch(:countries, item.countries).empty?

          Success(changes)
        end
      end
    end
  end
end
