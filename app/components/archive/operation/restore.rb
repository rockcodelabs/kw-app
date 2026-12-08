# frozen_string_literal: true

module Archive
  module Operation
    # Takes a document out of the trash. Doing it for a document that is not in the trash changes nothing.
    #
    # Success(document)
    class Restore
      include Dry::Monads[:result]

      def call(document:)
        document.update!(deleted_at: nil) if document.trashed?
        Success(document)
      end
    end
  end
end
