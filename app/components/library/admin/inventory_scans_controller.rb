# frozen_string_literal: true

module Library
  module Admin
    class InventoryScansController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_context

      def show
        @errors = []
        @scans = @item.scans.to_a
      end

      def create
        attributes = params.fetch(:scan, ActionController::Parameters.new).permit(:kind, :image)
        mutate(:create, kind: attributes[:kind], image: attributes[:image])
      end

      def update
        attributes = params.fetch(:scan, ActionController::Parameters.new).permit(:image)
        mutate(:update, image: attributes[:image])
      end

      def destroy
        mutate(:destroy)
      end

      def move
        mutate(:move, direction: params[:direction])
      end

      # The catalog fields form without any AI suggestion: the current values to edit by hand.
      def edit
        render_suggestion({})
      end

      def suggest
        options = { item: @item, scan_ids: params[:scan_ids] }
        options[:from_title] = true if params[:from_title] == '1'
        result = Inventory::Operation::SuggestMetadata.new.call(**options)
        if result.success?
          render_suggestion(result.success)
        else
          render_suggestion({}, ['Nie udało się pobrać propozycji. Wpisz dane ręcznie lub spróbuj ponownie.'],
                            status: :unprocessable_entity)
        end
      end

      def save_suggestion
        attributes = params.require(:item).permit(
          :title, :original_title, :publisher, :edition_info, :doc_type, :region_id, :description, :year,
          disciplines: [], countries: [], tag_ids: []
        ).to_h.symbolize_keys
        result = Inventory::Operation::SaveSuggestion.new.call(inventory: @inventory, item: @item, attributes: attributes)
        if result.success?
          redirect_to lookup_admin_inventory_path(@inventory, number: @item.item_id, selected_item_id: @item.id),
                      notice: 'Zapisano dane katalogowe', status: :see_other
        elsif result.failure == :closed
          redirect_to_report
        else
          render_suggestion(attributes, result.failure, status: :unprocessable_entity)
        end
      end

      private

      def render_suggestion(suggestion, errors = [], status: :ok)
        @item.reload if errors.any?
        @suggestion = suggestion
        @errors = errors
        @tags = Library::TagRecord.order(:name, :id)
        @regions = Library::RegionRecord.ordered.to_a
        render :suggestion, status: status
      end

      def load_context
        authorize! :manage, Library::ItemRecord
        @inventory = Library::InventoryRecord.find(params[:inventory_id])
        return redirect_to_report if @inventory.closed?

        @item = Library::ItemRecord.find(params[:item_id])
      end

      def mutate(action, **attributes)
        result = Inventory::Operation::ManageScan.new.call(
          inventory: @inventory, item: @item, action: action, id: params[:id], **attributes
        )
        if result.success?
          redirect_to after_mutation_path, status: :see_other
        else
          case result.failure
          when :closed then redirect_to_report
          when :not_found then head :not_found
          else
            if return_to_book?
              redirect_to after_mutation_path, alert: Array(result.failure).join(', '), status: :see_other
            else
              @errors = result.failure
              @scans = @item.scans.reload.to_a
              render :show, status: :unprocessable_entity
            end
          end
        end
      end

      def return_to_book?
        params[:return_to] == 'book'
      end

      def after_mutation_path
        if return_to_book?
          lookup_admin_inventory_path(@inventory, number: @item.item_id, selected_item_id: @item.id)
        else
          admin_inventory_item_scans_path(@inventory, @item.id)
        end
      end

      def redirect_to_report
        redirect_to report_admin_inventory_path(@inventory), status: :see_other
      end
    end
  end
end
