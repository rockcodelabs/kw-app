# frozen_string_literal: true

module Library
  module Admin
    # Saves the publication year typed on the book screen (the card shown while it is missing).
    class ItemYearsController < ::Admin::BaseController
      include BookScreenContext

      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_book_context

      def update
        result = Library::Inventory::Operation::UpdateYear.new.call(item: @item, year: params[:year])
        return redirect_with(notice: 'Zapisano rok wydania') if result.success?

        redirect_with(alert: alert_for(result.failure))
      end

      private

      def alert_for(failure)
        failure == :invalid_year ? 'Wpisz prawidłowy rok wydania (od 1 do 9999)' : 'Nie udało się zapisać roku wydania'
      end
    end
  end
end
