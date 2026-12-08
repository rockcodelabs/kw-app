# frozen_string_literal: true

module Library
  module Admin
    class InventoriesController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :authorize_library_management!
      before_action :load_inventory, only: %i[show lookup close report]

      def index
        prepare_index_page

        respond_to do |format|
          format.html do
            if @inventory
              redirect_to admin_inventory_path(@inventory)
            else
              render :index
            end
          end
          format.json do
            render json: {
              current: inventory_json(@inventory),
              inventories: @inventories.map { |inventory| inventory_json(inventory) }
            }
          end
        end
      end

      def show
        if request.format.html? && !@inventory.closed?
          report_result = prepare_round_page
          return render_operation_failure(report_result.failure) if report_result.failure?
        end

        respond_to do |format|
          format.html do
            if @inventory.closed?
              redirect_to report_admin_inventory_path(@inventory)
            else
              render :show
            end
          end
          format.json do
            render json: {
              inventory: inventory_json(@inventory),
              check_count: @inventory.checks.count
            }
          end
        end
      end

      def lookup
        return render_closed_lookup if @inventory.closed?

        @lookup_number = params[:number]
        @title_query = params[:title].to_s.squish
        if @title_query.present?
          assign_title_results(Library::Inventory::Operation::SearchTitle.new.call(query: @title_query))
          lookup_result = nil
        else
          lookup_result = Library::Inventory::Operation::Lookup.new.call(
            number: @lookup_number,
            selected_item_id: params[:selected_item_id]
          )
          assign_lookup_result(lookup_result)
        end

        if request.format.html?
          report_result = prepare_round_page
          return render_operation_failure(report_result.failure) if report_result.failure?
        end

        respond_to do |format|
          format.html { render :show }
          format.json { render_lookup_json(lookup_result) if lookup_result }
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
          format.html do
            redirect_to admin_inventory_path(inventory),
                        notice: 'Rozpoczęto inwentaryzację', status: :see_other
          end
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
          redirect_to admin_inventory_path(value),
                      alert: 'Inwentaryzacja jest już w toku', status: :see_other
        elsif code == :invalid
          @new_inventory = value
          prepare_index_page
          render :index, status: :unprocessable_entity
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
          format.html do
            redirect_to report_admin_inventory_path(inventory),
                        notice: 'Zamknięto inwentaryzację', status: :see_other
          end
          format.json { render json: { inventory: inventory_json(inventory) } }
        end
      end

      def render_report(report)
        @report = report

        respond_to do |format|
          format.html { render :report }
          format.csv do
            send_data Library::Inventory::ReportCsv.new(report).call, type: 'text/csv; charset=utf-8',
                      filename: "inwentaryzacja-#{report[:inventory].id}.csv"
          end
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
          format.html do
            redirect_to admin_inventories_path,
                        alert: 'Nie udało się wykonać operacji', status: :see_other
          end
          format.json { render json: { error: code }, status: :unprocessable_entity }
        end
      end

      def prepare_index_page
        @inventory = Library::InventoryRecord.current
        @inventories = Library::InventoryRecord.order(started_at: :desc)
        @new_inventory ||= Library::InventoryRecord.new
      end

      def prepare_round_page
        result = Library::Inventory::Operation::Report.new.call(inventory: @inventory)
        return result if result.failure?

        @report = result.success
        @new_item ||= Library::ItemRecord.new
        @show_new_item_form = true if params[:new_item].present?
        @next_number = Library::ItemRecord.next_number if @show_new_item_form
        @checked_item = @inventory.checked_items.find_by(id: params[:checked_item_id])
        @recent_checks = @inventory.checks.includes(:item).order(checked_at: :desc).limit(5)
        @today_count = @inventory.checks.where(checked_at: Time.zone.now.all_day).count
        @frequent_countries = Library::ItemRecord.frequent_countries
        @regions = Library::RegionRecord.ordered.includes(:region_countries).to_a
        result
      end

      def assign_title_results(result)
        if result.success?
          @title_results = result.success
        else
          @title_results = []
          @title_error = result.failure == :too_short ? :too_short : :database_error
        end
      end

      def assign_lookup_result(result)
        if result.success?
          @lookup_item = result.success
          return
        end

        code, value = result.failure
        case code
        when :unknown_number
          @unknown_number = value
          @show_new_item_form = true
        when :ambiguous_number, :invalid_selection
          @lookup_candidates = value
          @lookup_error = code
        else
          @lookup_error = code
        end
      end

      def render_closed_lookup
        respond_to do |format|
          format.html do
            redirect_to report_admin_inventory_path(@inventory),
                        alert: 'Inwentaryzacja jest już zamknięta'
          end
          format.json { render json: { error: :inventory_closed }, status: :conflict }
        end
      end

      def render_lookup_json(result)
        if result.success?
          render json: { item: item_json(result.success) }
          return
        end

        code, value = result.failure
        case code
        when :unknown_number
          render json: { error: code, number: value }, status: :not_found
        when :ambiguous_number, :invalid_selection
          render json: { error: code, candidates: items_json(value) },
                 status: code == :ambiguous_number ? :conflict : :unprocessable_entity
        else
          render json: { error: code || :database_error }, status: :internal_server_error
        end
      end

      def inventory_json(inventory)
        return unless inventory

        inventory.slice(:id, :name, :state, :started_at, :closed_at)
      end

      def item_json(item)
        item.slice(:id, :item_id, :title, :doc_type).merge(number: item.item_id)
      end

      def items_json(items)
        items.map { |item| item_json(item) }
      end
    end
  end
end
