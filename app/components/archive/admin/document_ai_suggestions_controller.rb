# frozen_string_literal: true

module Archive
  module Admin
    # The "Podpowiedz z AI (OpenAI)" button: the photos of the first pages are sent to OpenAI
    # (Archive::Operation::SuggestWithAi), and the answer is shown in the same prefilled edit form as the local
    # suggestion. Saves nothing. A POST, because it is an explicit, paid call to an external service that a
    # prefetching browser or a reload of a link must never repeat.
    class DocumentAiSuggestionsController < DocumentSuggestionsController
      def create
        suggestion_page
      end

      private

      def suggest
        Archive::Operation::SuggestWithAi.new.call(document: @document)
      end

      def source
        :ai
      end
    end
  end
end
