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

      private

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
          redirect_to admin_inventory_item_scans_path(@inventory, @item.id), status: :see_other
        else
          case result.failure
          when :closed then redirect_to_report
          when :not_found then head :not_found
          else
            @errors = result.failure
            @scans = @item.scans.reload.to_a
            render :show, status: :unprocessable_entity
          end
        end
      end

      def redirect_to_report
        redirect_to report_admin_inventory_path(@inventory), status: :see_other
      end
    end
  end
end
