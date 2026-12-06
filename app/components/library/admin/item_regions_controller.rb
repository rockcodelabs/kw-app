# frozen_string_literal: true

module Library
  module Admin
    # Puts a guide on a shelf (region) or takes it off, from the book screen.
    class ItemRegionsController < ::Admin::BaseController
      include BookScreenContext

      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_book_context

      ALERTS = {
        not_a_guide: 'Półkę ustawia się tylko przewodnikom',
        unknown_region: 'Wybierz półkę z listy'
      }.freeze

      def update
        result = Library::Inventory::Operation::UpdateRegion.new.call(item: @item, region_id: params[:region_id])
        return redirect_with(alert: ALERTS.fetch(result.failure, 'Nie udało się zapisać półki')) if result.failure?

        shelf = @item.shelf
        redirect_with(notice: shelf ? "Ustawiono półkę: #{shelf.label}" : 'Zdjęto z półki')
      end
    end
  end
end
