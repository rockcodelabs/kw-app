# frozen_string_literal: true

module Archive
  module Workers
    # Reads the text of one page photo with Tesseract and stores it with the page (`ocr_text`, `ocr_status`), so the
    # suggestions on the document screen are instant. Runs on the low priority `ocr` queue, one page at a time
    # (Archive::OcrLock). It never raises: a page that cannot be read is marked `failed` and the document stays
    # usable with manual entry. Safe to run twice: only a pending page is read.
    class ExtractPageTextWorker
      include Sidekiq::Worker

      sidekiq_options queue: :ocr, retry: false

      MAX_LOCK_TRIES = 120
      LOCK_RETRY_DELAY = 10

      def perform(page_id, attempt = 0)
        page = Archive::PageRecord.find_by(id: page_id)
        return unless page&.ocr_pending?
        return mark(page, :skipped) if page.content_type == 'application/pdf'

        return if Archive::OcrLock.with { read(page) }

        retry_later(page, attempt)
      end

      private

      def read(page)
        page.reload
        return unless page.ocr_pending? # another job read it while this one waited for the lock

        text = extract_text(page)
        text ? page.update_columns(ocr_text: text, ocr_status: status(:done)) : mark(page, :failed)
      rescue StandardError => e
        # The message only: never the text of a page.
        Rails.logger.error("[ExtractPageText] page #{page.id}: #{e.class}: #{e.message}")
        mark(page, :failed)
      end

      # The text (an empty string for a blank page), or nil when the page could not be read (the reason is logged,
      # never the text).
      def extract_text(page)
        file = Archive::FileStore.new.read(page)
        return not_read(page, file.failure) if file.failure?

        result = Archive::TextExtractor.new.call(data: file.value![:data])
        result.success? ? result.value! : not_read(page, result.failure)
      end

      def not_read(page, reason)
        Rails.logger.warn("[ExtractPageText] page #{page.id}: not read (#{reason})")
        nil
      end

      # Another page is being read: try again in a few seconds, and give up after a long time.
      def retry_later(page, attempt)
        return mark(page, :failed) if attempt >= MAX_LOCK_TRIES

        self.class.perform_in(LOCK_RETRY_DELAY, page.id, attempt + 1)
      end

      def mark(page, name)
        page.update_columns(ocr_status: status(name))
      end

      def status(name)
        Archive::PageRecord.ocr_statuses.fetch(name.to_s)
      end
    end
  end
end
