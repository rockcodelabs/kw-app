# frozen_string_literal: true

module Library
  module Admin
    class InventoriesController < ::Admin::BaseController
      before_action :authenticate_user!
      before_action :authorize_library_management!
      before_action :load_inventory, only: %i[show close report]

      def index
        @inventory = Library::InventoryRecord.current
        @inventories = Library::InventoryRecord.order(started_at: :desc)

        respond_to do |format|
          format.html { head :ok }
          format.json do
            render json: {
              current: inventory_json(@inventory),
              inventories: @inventories.map { |inventory| inventory_json(inventory) }
            }
          end
        end
      end

      def show
        respond_to do |format|
          format.html { head :ok }
          format.json do
            render json: {
              inventory: inventory_json(@inventory),
              check_count: @inventory.checks.count
            }
          end
        end
      end

      def create
        result = Library::Inventory::Operation::Start.new.call(name: inventory_params[:name])
        return render_started(result.success) if result.success?

        render_start_failure(result.failure)
      end

      def close
        result = Library::Inventory::Operation::Close.new.call(inventory: @inventory)
        return render_closed(result.success) if result.success?

        render_operation_failure(result.failure)
      end

      def report
        result = Library::Inventory::Operation::Report.new.call(inventory: @inventory)
        return render_report(result.success) if result.success?

        render_operation_failure(result.failure)
      end

      private

      def authorize_library_management!
        authorize! :manage, Library::ItemRecord
      end

      def load_inventory
        @inventory = Library::InventoryRecord.find(params[:id])
      end

      def inventory_params
        params.require(:inventory).permit(:name)
      end

      def render_started(inventory)
        respond_to do |format|
          format.html { redirect_to admin_inventory_path(inventory), notice: 'Rozpoczęto inwentaryzację' }
          format.json { render json: { inventory: inventory_json(inventory) }, status: :created }
        end
      end

      def render_start_failure(failure)
        code, value = failure

        respond_to do |format|
          format.html { render_start_html_failure(code, value) }
          format.json { render_start_json_failure(code, value) }
        end
      end

      def render_start_html_failure(code, value)
        if code == :already_in_progress
          redirect_to admin_inventory_path(value), alert: 'Inwentaryzacja jest już w toku'
        elsif code == :invalid
          head :unprocessable_entity
        else
          head :internal_server_error
        end
      end

      def render_start_json_failure(code, value)
        if code == :already_in_progress
          render json: { error: code, inventory: inventory_json(value) }, status: :conflict
        elsif code == :invalid
          render json: { error: code, errors: value.errors.to_hash(true) }, status: :unprocessable_entity
        else
          render json: { error: code || :database_error }, status: :internal_server_error
        end
      end

      def render_closed(inventory)
        respond_to do |format|
          format.html { redirect_to report_admin_inventory_path(inventory), notice: 'Zamknięto inwentaryzację' }
          format.json { render json: { inventory: inventory_json(inventory) } }
        end
      end

      def render_report(report)
        @report = report

        respond_to do |format|
          format.html { head :ok }
          format.json do
            render json: {
              inventory: inventory_json(report[:inventory]),
              found: items_json(report[:found]),
              lent_out: items_json(report[:lent_out]),
              missing: items_json(report[:missing]),
              duplicates: items_json(report[:duplicates]),
              added: items_json(report[:added])
            }
          end
        end
      end

      def render_operation_failure(failure)
        code = failure.first

        respond_to do |format|
          format.html { redirect_to admin_inventories_path, alert: 'Nie udało się wykonać operacji' }
          format.json { render json: { error: code }, status: :unprocessable_entity }
        end
      end

      def inventory_json(inventory)
        return unless inventory

        inventory.slice(:id, :name, :state, :started_at, :closed_at)
      end

      def items_json(items)
        items.map do |item|
          item.slice(:id, :item_id, :title, :doc_type).merge(number: item.item_id)
        end
      end
    end
  end
end
