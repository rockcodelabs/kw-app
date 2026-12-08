# frozen_string_literal: true

module Archive
  # What the archive pages show about a document: texts with fallbacks, the counterparty, the cover photo. Keeps
  # presentation out of the model; everything else is delegated to the document. Uses preloaded pages and
  # associations, so a list does not run a query per row.
  class DocumentPresenter < SimpleDelegator
    NO_TITLE = 'Bez tytułu'

    def title_text
      title.to_s.strip.presence || NO_TITLE
    end

    # :contractor, :member, :hint (only the name read from the document) or nil
    def counterparty_source
      return :contractor if contractor
      return :member if member

      :hint if counterparty_name.present?
    end

    def counterparty_label
      case counterparty_source
      when :contractor then contractor.name
      when :member then "#{member.first_name} #{member.last_name}".strip
      when :hint then counterparty_name.strip
      end
    end

    # No contractor and no member (a name hint is not a link).
    def unlinked?
      contractor.nil? && member.nil?
    end

    def date_text
      document_date&.strftime('%d.%m.%Y')
    end

    def numbers
      [['Nr KW', internal_number], ['Nr zewn.', external_number]]
        .select { |_, value| value.present? }
        .map { |label, value| "#{label}: #{value}" }
    end

    def page_count
      pages.size
    end

    def page_count_text
      count = page_count
      return 'Brak stron' if count.zero?

      "#{count} #{page_noun(count)}"
    end

    def first_page
      pages.first
    end

    # The pages that are photos, in order (a PDF is not shown in the viewer and has no text to read).
    def photo_pages
      pages.select { |page| page.content_type.to_s.start_with?('image/') }
    end

    # The number of a page in the whole document, as the page cards show it (a PDF counts too).
    def page_number(page)
      pages.index(page).to_i + 1
    end

    # The first page that is a photo (a PDF has no thumbnail).
    def cover_page
      pages.find { |page| page.content_type.to_s.start_with?('image/') }
    end

    # Can the text of the first pages be suggested from (Archive::Operation::SuggestFromText looks at the same pages)?
    # :none (no photo pages), :pending (the first one is still being read), :ready, :empty (nothing usable was read)
    def ocr_state
      read = pages.reject(&:ocr_skipped?).first(Archive::Operation::SuggestFromText::PAGES_READ)
      return :none if read.empty?
      return :pending if read.first.ocr_pending?

      read.any? { |page| page.ocr_done? && page.ocr_text.to_s.strip.present? } ? :ready : :empty
    end

    private

    def page_noun(count)
      Archive::PolishPlural.call(count, 'strona', 'strony', 'stron')
    end
  end
end
