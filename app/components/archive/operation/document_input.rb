# frozen_string_literal: true

module Archive
  module Operation
    # Validates and cleans the fields of a document (Archive::DocumentContract), shared by the operations that take
    # them: only the known fields come back, text is stripped, blank text becomes nil.
    #
    # Success(attributes) or Failure([:invalid, { field => [messages] }])
    module DocumentInput
      private

      def validate_input(attributes)
        result = Archive::DocumentContract.new.call(attributes.to_h)
        return Failure([:invalid, result.errors.to_h]) if result.failure?

        Success(result.to_h.transform_values { |value| value.is_a?(String) ? value.strip.presence : value })
      end
    end
  end
end
