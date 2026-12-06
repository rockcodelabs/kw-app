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
                                     :region_id, :description, :disciplines, :countries, :tag_ids)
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
            changes[:publishment_at] = yield PublicationYear.date(item, attributes[:year])
          end
          changes[:region_id] = yield shelf_id(item, changes) if changes.key?(:region_id)
          Success(changes)
        end

        # A blank value takes the item off its shelf. Only a guide (as it is after this save) can be on a shelf.
        def shelf_id(item, changes)
          return Success(nil) if changes[:region_id].blank?

          doc_type = changes.key?(:doc_type) ? changes[:doc_type] : item.doc_type
          return Failure(['Półkę ma tylko przewodnik.']) unless doc_type.to_s == 'guide'

          region = RegionRecord.find_by(id: changes[:region_id].to_s)
          region ? Success(region.id) : Failure(['Wybierz półkę z listy.'])
        end
      end
    end
  end
end
