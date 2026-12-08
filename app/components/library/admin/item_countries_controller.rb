# frozen_string_literal: true

module Library
  module Admin
    # Adds a country that is not in the catalog list and puts it on the book (from the book screen).
    class ItemCountriesController < ::Admin::BaseController
      include BookScreenContext

      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_book_context

      def create
        result = Inventory::Operation::AddCountry.new.call(item: @item, name: params[:name], code: params[:code])
        return redirect_with(notice: "Dodano kraj: #{result.success}") if result.success?

        redirect_with(alert: Array(result.failure).grep(String).join(', ').presence || 'Nie udało się dodać kraju')
      end
    end
  end
end
