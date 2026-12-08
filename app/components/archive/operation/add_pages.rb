# frozen_string_literal: true

module Archive
  module Operation
    # Adds uploaded photos or PDFs as the next pages of a document: all of them or none. Everything is validated
    # (type, size, 20 page limit) before the first file is stored. Locks the document, so two uploads at the same
    # time cannot exceed the limit.
    #
    # Success(pages) or Failure(:no_files) / Failure(:trashed) / Failure([:too_many_pages, room_left]) /
    # Failure([:invalid_file, messages]) / Failure([:database_error, error])
    class AddPages
      include Dry::Monads[:result, :do]

      def call(document:, files:)
        files = Array(files).select { |file| file.respond_to?(:original_filename) }
        return Failure(:no_files) if files.empty?

        document.with_lock { create_pages(document, files) }
      rescue ActiveRecord::RecordInvalid => e
        Failure([:invalid_file, e.record.errors.full_messages])
      rescue ActiveRecord::ActiveRecordError => e
        Failure([:database_error, e])
      end

      private

      def create_pages(document, files)
        failure = check_capacity(document, files.size)
        return failure if failure

        pages = build_pages(document, files)
        invalid = pages.reject(&:valid?)
        return Failure([:invalid_file, invalid.flat_map { |page| page.errors.full_messages }.uniq]) if invalid.any?

        save_all(pages)
        document.pages.reset
        Success(pages)
      end

      # nil when the document is open and has room for `count` more pages, else the Failure to return.
      def check_capacity(document, count)
        return Failure(:trashed) if document.trashed?

        room = Archive::PageRecord::MAX_PER_DOCUMENT - document.pages.count
        Failure([:too_many_pages, [room, 0].max]) if count > room
      end

      def build_pages(document, files)
        last_position = document.pages.maximum(:position).to_i
        files.each_with_index.map do |file, index|
          Archive::PageRecord.new(document: document, file: file, position: last_position + index + 1)
        end
      end

      # A failure after some pages were stored must not leave their files behind (the rollback only undoes the rows).
      def save_all(pages)
        pages.each(&:save!)
      rescue StandardError
        pages.each(&:remove_file!)
        raise
      end
    end
  end
end
