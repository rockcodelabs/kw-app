# frozen_string_literal: true

module Archive
  module Operation
    # Creates a document from its first photos (the phone flow: take photos, save, fill in later) and optionally
    # some fields. The document and its pages are created together or not at all.
    #
    # Success(document) or Failure([:invalid, { field => [messages] }]) plus every Failure of AddPages.
    class CreateDocument
      include Dry::Monads[:result, :do]
      include DocumentInput

      def call(user:, files:, attributes: {})
        attrs = yield validate_input(attributes)
        persist(user, attrs, files)
      end

      private

      def persist(user, attrs, files)
        document = nil
        pages_result = nil

        Archive::DocumentRecord.transaction do
          document = Archive::DocumentRecord.create!(attrs.merge(created_by: user))
          pages_result = Archive::Operation::AddPages.new.call(document: document, files: files)
          raise ActiveRecord::Rollback if pages_result.failure?
        end

        pages_result.failure? ? pages_result : Success(document)
      rescue ActiveRecord::RecordInvalid => e
        Failure([:invalid, e.record.errors.to_hash])
      end
    end
  end
end
