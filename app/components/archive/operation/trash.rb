# frozen_string_literal: true

module Archive
  module Operation
    # Moves a document to the trash. Nothing is deleted: the pages, their files, the links and the counterparty
    # stay, and Restore brings it all back. Doing it twice changes nothing.
    #
    # Success(document)
    class Trash
      include Dry::Monads[:result]

      def call(document:)
        document.update!(deleted_at: Time.current) unless document.trashed?
        Success(document)
      end
    end
  end
end
