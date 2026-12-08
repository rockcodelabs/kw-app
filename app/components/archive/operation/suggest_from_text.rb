# frozen_string_literal: true

module Archive
  module Operation
    # Suggests the fields of a document from the text OCR read from its first pages (docs/DOCUMENT_ARCHIVE_PLAN.md
    # decision 8: the default, local suggestion): see Archive::FieldGuesser. Also suggests the contractors that fit the
    # name or a NIP found in the text, and the members that fit the name. Nothing is saved: the person sees the
    # suggestion first (step 14).
    #
    # Success(fields:, contractors:, members:) or Failure(:pending) (the first page is still being read) or
    # Failure(:no_text) (nothing was read: no photo pages, reading failed, or blank pages)
    class SuggestFromText
      include Dry::Monads[:result]

      PAGES_READ = 2
      CONTRACTOR_LIMIT = 5

      def call(document:)
        pages = document.pages.reject(&:ocr_skipped?).first(PAGES_READ)
        return Failure(:no_text) if pages.empty?
        return Failure(:pending) if pages.first.ocr_pending?

        text = text_of(pages)
        text.strip.empty? ? Failure(:no_text) : Success(suggestions(Archive::FieldGuesser.new.call(text)))
      end

      private

      def text_of(pages)
        pages.select(&:ocr_done?).map(&:ocr_text).select(&:present?).join("\n")
      end

      def suggestions(guess)
        by_name = match(name: guess.fields[:counterparty_name])
        by_nip = guess.nips.flat_map { |nip| match(nip: nip)[:contractors] }
        { fields: guess.fields, contractors: (by_nip + by_name[:contractors]).uniq.first(CONTRACTOR_LIMIT),
          members: by_name[:members] }
      end

      def match(name: nil, nip: nil)
        Archive::Operation::MatchCounterparty.new.call(name: name, nip: nip).value!
      end
    end
  end
end
