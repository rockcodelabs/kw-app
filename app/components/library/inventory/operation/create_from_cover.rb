# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      # A new book from its cover photo (plan step 10b): the book gets the next free library number and is marked
      # found, the photo becomes its cover, and the AI is asked for catalog data to confirm. The title is a
      # placeholder until the librarian confirms the suggestion. When the photo is rejected nothing is left behind.
      class CreateFromCover
        include Dry::Monads[:result, :do]

        PLACEHOLDER_TITLE = 'Nowa książka (uzupełnij dane)'

        # @return [Dry::Monads::Result] Success({ item:, suggestion: Hash or nil }) (a nil suggestion means the AI
        #   could not help: the book exists with its cover and is filled in by hand) or Failure(Array of messages)
        def call(inventory:, image:, suggester: SuggestMetadata.new)
          return Failure(['Wybierz plik ze zdjęciem okładki']) unless image.is_a?(ActionDispatch::Http::UploadedFile)

          item = yield create_item(inventory)
          scan = yield add_cover(inventory, item, image)
          suggestion = suggester.call(item: item, scan_ids: [scan.id])

          Success(item: item, suggestion: suggestion.success? ? suggestion.success : nil)
        end

        private

        def create_item(inventory)
          result = CreateItem.new.call(inventory: inventory, attributes: { title: PLACEHOLDER_TITLE, doc_type: 'book' })
          return Success(result.success) if result.success?

          Failure(result.failure.first == :inventory_closed ? ['Inwentaryzacja jest już zamknięta'] : ['Nie udało się dodać książki'])
        end

        def add_cover(inventory, item, image)
          result = ManageScan.new.call(inventory: inventory, item: item, action: :create, kind: 'cover', image: image)
          return Success(item.scans.reload.first) if result.success?

          discard(item)
          Failure(result.failure.is_a?(Array) ? result.failure : ['Nie udało się zapisać zdjęcia'])
        end

        def discard(item)
          ItemRecord.transaction do
            item.inventory_checks.destroy_all
            item.destroy
          end
        end
      end
    end
  end
end
