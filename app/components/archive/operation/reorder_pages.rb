# frozen_string_literal: true

module Archive
  module Operation
    # Moves one page up or down by one place (the page order a phone user can change). The pages are renumbered
    # 1..n, so gaps and duplicates in the numbers are repaired as a side effect.
    #
    # Success(pages in the new order) or Failure(:invalid_direction) / Failure(:trashed) / Failure(:not_found)
    class ReorderPages
      include Dry::Monads[:result]

      OFFSETS = { 'up' => -1, 'down' => 1 }.freeze

      def call(document:, page_id:, direction:)
        offset = OFFSETS[direction.to_s]
        return Failure(:invalid_direction) unless offset

        document.with_lock { move(document, page_id, offset) }
      end

      private

      def move(document, page_id, offset)
        return Failure(:trashed) if document.trashed?

        pages = document.pages.reload.to_a
        index = pages.index { |page| page.id.to_s == page_id.to_s }
        return Failure(:not_found) unless index

        swap(pages, index, index + offset)
        renumber(document, pages)
        Success(pages)
      end

      def renumber(document, pages)
        pages.each_with_index { |page, position| page.update_columns(position: position + 1) }
        document.pages.reset
      end

      # A page at the edge stays where it is.
      def swap(pages, index, neighbor)
        pages[index], pages[neighbor] = pages[neighbor], pages[index] if neighbor.between?(0, pages.size - 1)
      end
    end
  end
end
