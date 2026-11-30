# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class SaveSuggestion
        include Dry::Monads[:result, :do]

        def call(inventory:, item:, attributes:)
          inventory.with_lock do
            if inventory.closed?
              Failure(:closed)
            else
              item.with_lock do
                changes = yield catalog_changes(item, attributes)
                item.update!(changes)
                Success(item)
              end
            end
          end
        rescue ActiveRecord::RecordInvalid => error
          Failure(error.record.errors.full_messages)
        rescue ActiveRecord::RecordNotFound
          Failure(['Wybrano nieistniejący tag lub egzemplarz.'])
        end

        private

        def catalog_changes(item, attributes)
          changes = attributes.slice(:title, :original_title, :publisher, :edition_info, :doc_type,
                                     :region, :description, :disciplines, :countries, :tag_ids)
          if changes.key?(:doc_type)
            changes[:doc_type] = changes[:doc_type].presence
            unless changes[:doc_type].nil? || ItemRecord.doc_types.key?(changes[:doc_type])
              return Failure(['Wybierz prawidłowy rodzaj publikacji.'])
            end
          end

          if changes.key?(:tag_ids)
            ids = changes[:tag_ids].compact_blank.uniq
            unless ids.all? { |id| id.to_s.match?(/\A[1-9][0-9]{0,18}\z/) } && TagRecord.where(id: ids).count == ids.size
              return Failure(['Wybierz istniejące tagi.'])
            end
            changes[:tag_ids] = ids
          end

          if changes.key?(:description) && changes[:description] != item.description
            changes[:description] = ActionController::Base.helpers.sanitize(changes[:description])
          end
          if attributes.key?(:year)
            changes[:publishment_at] = yield publication_date(item, attributes[:year])
          end
          Success(changes)
        end

        def publication_date(item, input)
          return Success(nil) if input.blank?

          year = Integer(input.to_s, 10, exception: false)
          return Failure(['Wpisz prawidłowy rok wydania.']) unless year&.between?(1, 9999)

          Success(item.publishment_at&.year == year ? item.publishment_at : Date.new(year))
        end
      end
    end
  end
end
