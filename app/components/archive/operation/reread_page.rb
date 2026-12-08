# frozen_string_literal: true

module Archive
  module Operation
    # Reads a page again whose text could not be read (the "Odczytaj ponownie" button): back to pending, then the
    # reading is queued like after an upload. Only a failed page can be read again, so a page that was read is never
    # overwritten and a double click queues nothing twice.
    #
    # Success(page) or Failure(:trashed) / Failure(:not_found) / Failure(:not_failed)
    class RereadPage
      include Dry::Monads[:result]

      def call(document:, page_id:)
        result = document.with_lock { reset_page(document, page_id) }
        result.bind { |page| queue(page) }
      end

      private

      def reset_page(document, page_id)
        return Failure(:trashed) if document.trashed?

        page = document.pages.find_by(id: page_id)
        return Failure(:not_found) unless page
        return Failure(:not_failed) unless page.ocr_failed?

        page.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('pending'), ocr_text: nil)
        Success(page)
      end

      # A queue (Redis) that is down must not fail the click: the page stays pending (rake archive:requeue_ocr).
      def queue(page)
        Archive::Workers::ExtractPageTextWorker.perform_async(page.id, 0)
        Success(page)
      rescue StandardError => e
        Rails.logger.error("[ExtractPageText] page #{page.id}: could not queue: #{e.class}: #{e.message}")
        Success(page)
      end
    end
  end
end
