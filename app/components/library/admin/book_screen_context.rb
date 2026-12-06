# frozen_string_literal: true

module Library
  module Admin
    # Shared by the controllers that change one thing of a book from the book screen of an inventory round
    # (labels and countries, shelf, year): librarian only, then back to the same book screen.
    module BookScreenContext
      extend ActiveSupport::Concern

      private

      def load_book_context
        authorize! :manage, Library::ItemRecord
        @inventory = Library::InventoryRecord.find(params[:inventory_id])
        @item = Library::ItemRecord.find(params[:item_id])
      end

      def redirect_with(flash_options)
        redirect_to book_screen_path, status: :see_other, **flash_options
      end

      # The book screen of an open inventory, the report of a closed one.
      def book_screen_path
        if @inventory.closed?
          report_admin_inventory_path(@inventory)
        elsif @item.item_id
          lookup_admin_inventory_path(@inventory, number: @item.item_id, selected_item_id: @item.id)
        else
          admin_inventory_path(@inventory)
        end
      end
    end
  end
end
