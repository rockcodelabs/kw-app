# frozen_string_literal: true

require 'tempfile'

module Library
  module Operation
    # Copies the image files of the old `attachments` column into `library_item_scans` (kind `other`; the cover
    # of a list row falls back to the first scan, see ItemRecord#cover_scan). See docs/LIBRARY_INVENTORY_PLAN.md,
    # step 15.
    #
    # - Dry run by default: nothing is read from storage or written.
    # - The originals in `attachments` are never touched (rollback, and the PDFs stay there).
    # - Items that already have scans are skipped, so running it twice copies nothing twice.
    # - At most ScanRecord::MAX_PER_ITEM scans per item; the rest is reported as left over.
    # - Only jpg, jpeg, png and webp can become scans (the scan uploader's allowlist); other image types and
    #   non-images stay in `attachments` and are counted as skipped.
    # - One transaction per item: when one file fails the item gets no scans and the others continue.
    class MigrateLegacyImages
      include Dry::Monads[:result]

      SCAN_EXTENSIONS = %w[jpg jpeg png webp].freeze
      # Reads the bytes of one stored attachment (downloaded from the storage URL in production).
      DEFAULT_READER = lambda do |item, filename|
        uploader = item.attachments.find { |entry| File.basename(entry.path.to_s) == filename }
        FileBytes.read(uploader) if uploader
      end

      # @param apply [Boolean] false (default) = dry run
      # @param reader [#call] gets (item, filename) and returns the bytes (injected in specs)
      # @return [Dry::Monads::Result] Success(Hash with counts and one row per item) or Failure(Hash)
      def call(apply: false, reader: DEFAULT_READER)
        rows = candidate_items.map { |item| process(item, apply: apply, reader: reader) }
        Success(summary(rows).merge(applied: apply, items: rows))
      rescue ActiveRecord::ActiveRecordError => e
        Failure(error: e.class.name, message: e.message)
      end

      private

      def candidate_items
        ItemRecord.where("attachments IS NOT NULL AND attachments NOT IN ('', '[]', 'null')").order(:item_id, :id)
      end

      def process(item, apply:, reader:)
        files = filenames(item)
        images, others = files.partition { |file| scan_image?(file) }
        row = { id: item.id, number: item.item_id, files: files.size, other_files: others.size }
        return row.merge(status: :has_scans) if item.scans.exists?
        return row.merge(status: :no_images) if images.empty?

        room = ScanRecord::MAX_PER_ITEM
        copy = images.first(room)
        row = row.merge(copy: copy.size, left_over: images.size - copy.size)
        return row.merge(status: :would_copy) unless apply

        write(item, copy, reader, row)
      end

      # The stored file names, read from the column itself so no storage connection is needed to plan.
      def filenames(item)
        Array(JSON.parse(item.read_attribute_before_type_cast(:attachments).to_s)).map(&:to_s)
      rescue JSON::ParserError
        []
      end

      def write(item, files, reader, row)
        ItemRecord.transaction do
          files.each_with_index do |file, index|
            create_scan(item, file, index, reader)
          end
        end
        row.merge(status: :copied)
      rescue StandardError => e
        row.merge(status: :failed, error: "#{e.class}: #{e.message}")
      end

      def create_scan(item, name, index, reader)
        Tempfile.create([File.basename(name, '.*'), File.extname(name)], binmode: true) do |temp|
          bytes = reader.call(item, name)
          raise IOError, "file #{name} is empty or missing in the storage" if bytes.blank?

          temp.write(bytes)
          temp.flush
          temp.rewind
          item.scans.create!(kind: :other, position: index, image: temp)
        end
      end

      def scan_image?(file)
        SCAN_EXTENSIONS.include?(File.extname(file).delete('.').downcase)
      end

      def summary(rows)
        by_status = ->(status) { rows.count { |row| row[:status] == status } }
        {
          total: rows.size,
          would_copy: by_status.call(:would_copy),
          copied: by_status.call(:copied),
          has_scans: by_status.call(:has_scans),
          no_images: by_status.call(:no_images),
          failed: by_status.call(:failed),
          images: rows.sum { |row| row[:copy].to_i },
          left_over: rows.sum { |row| row[:left_over].to_i }
        }
      end
    end
  end
end
