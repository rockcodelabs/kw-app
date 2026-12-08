# frozen_string_literal: true

module Archive
  # Guesses the fields of a document from the text OCR read from its first pages (docs/DOCUMENT_ARCHIVE_PLAN.md
  # decisions 4 and 8): kind, title, date, the number printed on it, and the name of the other side. The author is not
  # guessed (a signature is not reliable text). Only fields that were found are returned, so nothing is invented.
  #
  # `fields` is a Hash with any of :kind, :title, :document_date, :external_number, :counterparty_name; `nips` are the
  # valid NIP numbers found, which identify a contractor exactly.
  class FieldGuesser
    Guess = Struct.new(:fields, :nips)

    MAX_TEXT = 20_000

    def call(text)
      text = text.to_s.slice(0, MAX_TEXT)
      return Guess.new({}, []) if text.strip.empty?

      Guess.new(fields(text), Archive::Guess::Nips.call(text))
    end

    private

    def fields(text)
      kind = Archive::Guess::Kind.call(text)
      counterparty = Archive::Guess::Counterparty.call(text, kind: kind)
      {
        kind: kind,
        title: Archive::Guess::Title.call(text, kind: kind) || fallback_title(kind, counterparty),
        document_date: Archive::Guess::Dates.call(text),
        external_number: Archive::Guess::Number.call(text),
        counterparty_name: counterparty
      }.compact
    end

    # A letter with no subject still gets a title that says who wrote it.
    def fallback_title(kind, counterparty)
      "Pismo - #{counterparty}" if kind == 'letter' && counterparty
    end
  end
end
