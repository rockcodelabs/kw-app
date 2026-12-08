# frozen_string_literal: true

module Archive
  module Operation
    # Removes one page of a document, including its stored files, and closes the gap in the page numbers.
    #
    # Success(page) or Failure(:trashed) / Failure(:not_found)
    class RemovePage
      include Dry::Monads[:result]

      def call(document:, page_id:)
        document.with_lock { destroy_page(document, page_id) }
      end

      private

      def destroy_page(document, page_id)
        return Failure(:trashed) if document.trashed?

        page = document.pages.find_by(id: page_id)
        return Failure(:not_found) unless page

        page.destroy!
        document.renumber_pages!
        Success(page)
      end
    end
  end
end
