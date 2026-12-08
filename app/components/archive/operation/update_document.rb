# frozen_string_literal: true

module Archive
  module Operation
    # Changes the fields of a document. Only the fields that are given are changed; a blank value clears the field.
    # Choosing a contractor clears the member and the other way round, so a counterparty can be switched with one
    # field. The editor is recorded in the history by PaperTrail (whodunnit is set per request).
    #
    # Success(document) or Failure(:trashed) / Failure([:invalid, { field => [messages] }])
    class UpdateDocument
      include Dry::Monads[:result, :do]
      include DocumentInput

      def call(document:, attributes:)
        return Failure(:trashed) if document.trashed?

        attrs = yield validate_input(attributes)
        persist(document, switch_counterparty(attrs))
      end

      private

      def switch_counterparty(attrs)
        attrs = attrs.dup
        attrs[:user_id] = nil if attrs[:contractor_id] && !attrs.key?(:user_id)
        attrs[:contractor_id] = nil if attrs[:user_id] && !attrs.key?(:contractor_id)
        attrs
      end

      def persist(document, attrs)
        document.update!(attrs)
        Success(document)
      rescue ActiveRecord::RecordInvalid => e
        Failure([:invalid, e.record.errors.to_hash])
      end
    end
  end
end
