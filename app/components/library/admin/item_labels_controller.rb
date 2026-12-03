# frozen_string_literal: true

module Library
  module Admin
    # The label PNG (number or country) printed from the book screen, and the book's countries.
    class ItemLabelsController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_context

      def show
        respond_to do |format|
          format.html { redirect_to book_screen_path, status: :see_other }
          format.png { send_label_png }
        end
      end

      def update
        operation = Inventory::Operation::UpdateCountries
        add = operation.normalize(params[:country])
        remove = operation.normalize(params[:remove_country])
        return redirect_with(alert: 'Wybierz kraj z listy') if add.empty? && remove.empty?

        result = operation.new.call(item: @item, add: add, remove: remove)
        return redirect_with(notice: remove.any? ? 'Usunięto kraj' : 'Dodano kraj') if result.success?

        redirect_with(alert: update_alert(result.failure))
      end

      private

      def load_context
        return head(:forbidden) if request.format.png? && !can?(:manage, Library::ItemRecord)

        authorize! :manage, Library::ItemRecord
        @inventory = Library::InventoryRecord.find(params[:inventory_id])
        @item = Library::ItemRecord.find(params[:item_id])
      end

      def update_alert(failure)
        failure == :invalid_country ? 'Wybierz kraj z listy' : 'Nie udało się zapisać kraju'
      end

      def send_label_png
        return head :not_found unless @item.item_id

        country = params[:country].to_s
        return send_number_png if country.blank?

        send_country_png(country)
      end

      def send_number_png
        send_png(Library::Label::Image.new(number: @item.item_id).png, "etykieta-#{@item.item_id}.png")
      end

      def send_country_png(country)
        return head :not_found unless Library::Label::Flags.supported?(country)

        code = Library::Label::Flags.code(country).downcase
        send_png(Library::Label::FlagImage.new(country: country).png, "flaga-#{code}.png")
      end

      def send_png(png, filename)
        send_data png, type: 'image/png', disposition: 'inline', filename: filename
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
