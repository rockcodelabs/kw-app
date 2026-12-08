# frozen_string_literal: true

module Archive
  module Operation
    # Deletes a document for good: the row, its pages and their stored files (CarrierWave removes them when the
    # transaction commits) and its links to settlement contracts. Only a document that is already in the trash can
    # be purged, so deleting for good always takes two steps. The history keeps a `destroy` entry with the editor.
    #
    # Success(document) or Failure(:not_trashed)
    class Purge
      include Dry::Monads[:result]

      def call(document:)
        return Failure(:not_trashed) unless document.trashed?

        document.destroy!
        Success(document)
      end
    end
  end
end
