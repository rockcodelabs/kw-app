# frozen_string_literal: true

module Archive
  module Operation
    # The optional "Podpowiedz z AI" suggestion (docs/DOCUMENT_ARCHIVE_PLAN.md decision 8): the photos of the first two
    # pages go to an external service (Archive::VisionClient), whose answer is validated like anything a person types
    # (Archive::DocumentContract) before it is shown. A value that is not valid is left out, never repaired, and
    # nothing is saved: the person sees the suggestion first, like the local one (SuggestFromText).
    #
    # Success(fields:, contractors:, members:), the same shape as SuggestFromText, or one of
    # Failure(:no_images) (no photo page), Failure(:not_found) / Failure(:storage_error) (the stored photo cannot be
    # read), Failure(:nothing_found), or the failure of the service (see Archive::VisionClient).
    class SuggestWithAi
      include Dry::Monads[:result, :do]

      PAGES_SENT = 2
      FIELDS = %w[kind title author document_date external_number counterparty_name].freeze

      def initialize(client: Archive::VisionClient.new)
        @client = client
      end

      def call(document:)
        images = yield read_images(document)
        answer = yield @client.call(images: images)
        fields = clean(answer)
        return Failure(:nothing_found) if fields.empty?

        Success(fields: fields, **parties(fields[:counterparty_name]))
      end

      private

      def read_images(document)
        pages = photo_pages(document)
        return Failure(:no_images) if pages.empty?

        files = pages.map { |page| Archive::FileStore.new.read(page) }
        files.find(&:failure?) || Success(files.map { |file| file.value!.slice(:content_type, :data) })
      end

      def photo_pages(document)
        document.pages.select { |page| page.content_type.to_s.start_with?('image/') }.first(PAGES_SENT)
      end

      # Only the known fields, as plain text on one line; what the contract refuses is dropped.
      def clean(answer)
        given = FIELDS.to_h { |name| [name.to_sym, text(answer[name])] }.compact
        invalid = validate(given).errors.to_h.keys
        validate(given.except(*invalid)).to_h
      end

      def text(value)
        value.is_a?(String) ? value.squish.presence : nil
      end

      def validate(fields)
        Archive::DocumentContract.new.call(fields)
      end

      def parties(name)
        return { contractors: [], members: [] } if name.blank?

        Archive::Operation::MatchCounterparty.new.call(name: name).value!
      end
    end
  end
end
