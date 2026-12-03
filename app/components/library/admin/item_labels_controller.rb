# frozen_string_literal: true

module Library
  module Admin
    class ItemLabelsController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      RETURN_TARGETS = %w[book list].freeze

      before_action :authenticate_user!
      before_action :load_context

      def show
        respond_to do |format|
          format.html { @frequent_countries = Library::ItemRecord.frequent_countries }
          format.png do
            return head :not_found unless @item.item_id

            if params[:country].present?
              return head :not_found unless Library::Label::Flags.supported?(params[:country].to_s)

              png = Library::Label::FlagImage.new(country: params[:country].to_s).png
              filename = "flaga-#{Library::Label::Flags.code(params[:country].to_s).downcase}.png"
            else
              png = Library::Label::Image.new(number: @item.item_id).png
              filename = "etykieta-#{@item.item_id}.png"
            end
            send_data png, type: 'image/png', disposition: 'inline', filename: filename
          end
        end
      end

      def update
        result = Inventory::Operation::UpdateLabel.new.call(
          item: @item,
          label_status: params[:label_status],
          flag_needed: params[:flag_needed],
          printed: params[:printed],
          country: params[:country],
          require_country: ActiveModel::Type::Boolean.new.cast(params[:require_country]) || false
        )

        if result.success?
          redirect_to after_update_path, notice: update_notice, status: :see_other
        else
          redirect_to after_update_path, alert: update_alert(result.failure), status: :see_other
        end
      end

      private

      def load_context
        return head(:forbidden) if request.format.png? && !can?(:manage, Library::ItemRecord)

        authorize! :manage, Library::ItemRecord
        @inventory = Library::InventoryRecord.find(params[:inventory_id])
        @item = Library::ItemRecord.find(params[:item_id])
      end

      def after_update_path
        target = params[:return_to].to_s
        target = nil unless RETURN_TARGETS.include?(target)

        case target
        when 'book'
          if @inventory.in_progress? && @item.item_id
            lookup_admin_inventory_path(@inventory, number: @item.item_id, selected_item_id: @item.id)
          else
            admin_inventory_item_label_path(@inventory, @item.id)
          end
        when 'list' then labels_admin_inventory_path(@inventory)
        else admin_inventory_item_label_path(@inventory, @item.id)
        end
      end

      def update_alert(failure)
        case failure
        when :country_required then 'Wybierz kraj, aby przygotować flagę'
        when :invalid_country then 'Wybierz kraj z listy'
        else 'Nie udało się zapisać stanu etykiety'
        end
      end

      def update_notice
        case params[:printed]
        when 'label' then 'Zapisano: etykieta wydrukowana'
        when 'flag' then 'Zapisano: flaga wydrukowana'
        else 'Zapisano stan etykiety'
        end
      end
    end
  end
end
