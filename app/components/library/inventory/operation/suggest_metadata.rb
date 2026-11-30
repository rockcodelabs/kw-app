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

        def call(item:, scan_ids:)
          scans = yield selected_scans(item, scan_ids)
          images = scans.map { |scan| yield prepare_image(scan) }
          tags = TagRecord.order(:id).pluck(:id, :name).map { |id, name| { id: id, name: name } }
          suggestion = yield @client.call(images: images, tags: tags)
          result = SuggestionContract.new(tag_ids: tags.pluck(:id)).call(suggestion)

          result.success? ? Success(result.to_h) : Failure([:invalid_suggestion, result.errors.to_h])
        end

        private

        def selected_scans(item, scan_ids)
          return Failure(:invalid_scans) unless item.persisted? && scan_ids.is_a?(Array) &&
                                                scan_ids.size.between?(1, ScanRecord::MAX_PER_ITEM)

          ids = scan_ids.map(&:to_s)
          return Failure(:invalid_scans) unless ids.uniq == ids && ids.all? { |id| id.match?(/\A[1-9][0-9]{0,18}\z/) }

          scans = item.scans.where(id: ids).to_a
          scans.size == ids.size ? Success(scans) : Failure(:invalid_scans)
        end

        def prepare_image(scan)
          bytes = scan.image.file&.read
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
