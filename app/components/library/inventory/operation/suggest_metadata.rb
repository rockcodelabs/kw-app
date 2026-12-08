# frozen_string_literal: true

require 'image_processing/mini_magick'
require 'tempfile'

module Library
  module Inventory
    module Operation
      class SuggestMetadata
        include Dry::Monads[:result, :do]

        MAX_IMAGE_BYTES = 10.megabytes

        def initialize(client: VisionClient.new)
          @client = client
        end

        # from_title: no scans are sent; the known text data of the item is sent instead (scan_ids are ignored).
        def call(item:, scan_ids:, from_title: false)
          return Failure(:missing_title) if from_title && item.title.to_s.strip.empty?

          scans = from_title ? [] : yield(selected_scans(item, scan_ids))
          images = scans.map { |scan| yield prepare_image(scan) }
          tags = TagRecord.order(:id).pluck(:id, :name).map { |id, name| { id: id, name: name } }
          regions = shelves
          suggestion = yield @client.call(images: images, tags: tags, regions: regions,
                                          item_text: from_title ? item_text(item) : nil)
          result = SuggestionContract.new(tag_ids: tags.pluck(:id), region_names: regions.pluck(:name)).call(suggestion)

          result.success? ? Success(result.to_h) : Failure([:invalid_suggestion, result.errors.to_h])
        end

        private

        # The shelves in shelf order with their countries: what the model may choose from.
        def shelves
          RegionRecord.ordered.includes(:region_countries).map { |region| { name: region.name, countries: region.countries } }
        end

        def item_text(item)
          { title: item.title, original_title: item.original_title, publisher: item.publisher,
            edition_info: item.edition_info, doc_type: item.doc_type, countries: item.countries }
        end

        def selected_scans(item, scan_ids)
          return Failure(:invalid_scans) unless item.persisted? && scan_ids.is_a?(Array) &&
                                                scan_ids.size.between?(1, ScanRecord::MAX_PER_ITEM)

          ids = scan_ids.map(&:to_s)
          return Failure(:invalid_scans) unless ids.uniq == ids && ids.all? { |id| id.match?(/\A[1-9][0-9]{0,18}\z/) }

          scans = item.scans.where(id: ids).to_a
          scans.size == ids.size ? Success(scans) : Failure(:invalid_scans)
        end

        def prepare_image(scan)
          bytes = Library::FileBytes.read(scan.image)
          return Failure(:scan_unavailable) unless bytes.present? && bytes.bytesize <= MAX_IMAGE_BYTES

          Tempfile.create('library-scan', binmode: true) do |source|
            source.write(bytes)
            source.flush
            output = ImageProcessing::MiniMagick.source(source.path).convert('jpg').strip.call
            begin
              Success(kind: scan.kind, content_type: 'image/jpeg', data: File.binread(output.path))
            ensure
              output.close!
            end
          end
        rescue Excon::Error, IOError, SystemCallError, MiniMagick::Error
          Failure(:scan_unavailable)
        end
      end
    end
  end
end
