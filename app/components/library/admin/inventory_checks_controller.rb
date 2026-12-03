# frozen_string_literal: true

module Library
  module Admin
    class InventoryChecksController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :authorize_library_management!
      before_action :load_inventory

      def create
        result = Library::Inventory::Operation::Check.new.call(
          inventory: @inventory,
          number: params[:number],
          selected_item_id: params[:selected_item_id],
          note: params[:note],
          label_status: params[:label_status],
          flag_needed: params[:flag_needed],
          country: params[:country]
        )

        return render_checked(result.success) if result.success?

        render_check_failure(result.failure)
      end

      def create_item
        result = Library::Inventory::Operation::CreateItem.new.call(
          inventory: @inventory,
          attributes: item_params
        )

        return render_created_item(result.success) if result.success?

        render_create_item_failure(result.failure)
      end

      private

      def authorize_library_management!
        authorize! :manage, Library::ItemRecord
      end

      def load_inventory
        @inventory = Library::InventoryRecord.find(params[:inventory_id])
      end

      def item_params
        params.require(:item).permit(
          :title, :original_title, :description, :doc_type, :edition_info, :publisher,
          :publishment_at, :reading_room, :region,
          disciplines: [], countries: [], author_ids: [], tag_ids: []
        )
      end

      def render_checked(item)
        respond_to do |format|
          format.html do
            redirect_to admin_inventory_path(@inventory, checked_item_id: item.id),
                        notice: 'Oznaczono egzemplarz jako znaleziony', status: :see_other
          end
          format.json { render json: { item: item_json(item) } }
        end
      end

      def render_created_item(item)
        respond_to do |format|
          format.html do
            redirect_to admin_inventory_path(@inventory, checked_item_id: item.id),
                        notice: 'Dodano i oznaczono nowy egzemplarz', status: :see_other
          end
          format.json { render json: { item: item_json(item) }, status: :created }
        end
      end

      def render_check_failure(failure)
        code, value = failure

        respond_to do |format|
          format.html { render_check_html_failure(code) }
          format.json { render_check_json_failure(code, value) }
        end
      end

      def render_check_html_failure(code)
        if code == :inventory_closed
          redirect_to report_admin_inventory_path(@inventory),
                      alert: check_error_message(code), status: :see_other
        else
          redirect_to lookup_admin_inventory_path(@inventory, number: params[:number]),
                      alert: check_error_message(code), status: :see_other
        end
      end

      def render_check_json_failure(code, value)
        case code
        when :unknown_number
          render json: { error: code, number: value }, status: :not_found
        when :ambiguous_number, :invalid_selection
          render json: { error: code, candidates: items_json(value) },
                 status: code == :ambiguous_number ? :conflict : :unprocessable_entity
        when :inventory_closed
          render json: { error: code }, status: :conflict
        when :invalid_label_status, :invalid_country
          render json: { error: code }, status: :unprocessable_entity
        when :invalid
          render json: { error: code, errors: value.errors.to_hash(true) }, status: :unprocessable_entity
        else
          render json: { error: code || :database_error }, status: :internal_server_error
        end
      end

      def render_create_item_failure(failure)
        code, value = failure

        respond_to do |format|
          format.html { render_create_item_html_failure(code, value) }
          format.json { render_create_item_json_failure(code, value) }
        end
      end

      def render_create_item_html_failure(code, value)
        if code == :inventory_closed
          redirect_to report_admin_inventory_path(@inventory),
                      alert: 'Inwentaryzacja jest już zamknięta', status: :see_other
        elsif code == :invalid
          render_invalid_item(value)
        else
          redirect_to admin_inventory_path(@inventory, new_item: 1),
                      alert: 'Nie udało się dodać egzemplarza', status: :see_other
        end
      end

      def render_invalid_item(item)
        report_result = Library::Inventory::Operation::Report.new.call(inventory: @inventory)
        return render_inventory_failure if report_result.failure?

        @report = report_result.success
        @new_item = item
        @show_new_item_form = true
        @next_number = Library::ItemRecord.next_number
        @recent_checks = @inventory.checks.includes(:item).order(checked_at: :desc).limit(5)
        @today_count = @inventory.checks.where(checked_at: Time.zone.now.all_day).count
        @print_count = Library::ItemRecord.awaiting_print.count
        @frequent_countries = Library::ItemRecord.frequent_countries
        render template: 'library/admin/inventories/show', status: :unprocessable_entity
      end

      def render_inventory_failure
        redirect_to admin_inventories_path,
                    alert: 'Nie udało się wczytać inwentaryzacji', status: :see_other
      end

      def render_create_item_json_failure(code, value)
        if code == :invalid
          render json: { error: code, errors: value.errors.to_hash(true) }, status: :unprocessable_entity
        elsif code == :inventory_closed
          render json: { error: code }, status: :conflict
        else
          render json: { error: code || :database_error }, status: :internal_server_error
        end
      end

      def check_error_message(code)
        {
          unknown_number: 'Nie znaleziono egzemplarza o tym numerze',
          invalid_label_status: 'Wybierz prawidłowy stan etykiety',
          invalid_country: 'Wybierz kraj z listy',
          ambiguous_number: 'Ten numer ma kilka egzemplarzy, wybierz właściwy',
          invalid_selection: 'Wybrany egzemplarz nie ma tego numeru',
          inventory_closed: 'Inwentaryzacja jest już zamknięta'
        }.fetch(code, 'Nie udało się oznaczyć egzemplarza')
      end


      def item_json(item)
        item.slice(
          :id, :title, :original_title, :description, :doc_type, :edition_info, :publisher,
          :publishment_at, :reading_room, :disciplines, :countries, :region
        ).merge(number: item.item_id)
      end

      def items_json(items)
        items.map { |item| item_json(item) }
      end
    end
  end
end
