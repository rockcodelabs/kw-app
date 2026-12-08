# frozen_string_literal: true

module Archive
  module Admin
    # The archive list, adding a document, and the document screen with its fields. Who may do what is decided by
    # Ability (office: add, see and edit active documents; office_king and admin: everything). Mutations answer with
    # a 303 redirect, a failed form is shown again with 422.
    class DocumentsController < ::Admin::BaseController
      include FailureMessages
      include DocumentFormFields
      include DocumentFormFields

      PER_PAGE = 20
      FILTERS = %i[q kind year contractor_id user_id unlinked].freeze
      FIELDS = %i[kind title author counterparty_name internal_number external_number document_date].freeze

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!
      helper_method :panel

      def index
        authorize! :index, Archive::DocumentRecord
        scope = Archive::DocumentRecord.accessible_by(current_ability).active

        @filters = filter_params
        @documents = Archive::Search.new(scope).call(@filters).page(params[:page]).per(PER_PAGE)
        @years = Archive::Search.available_years(scope)
        load_active_filter_labels
        response.headers['Cache-Control'] = 'private, no-store'
      end

      def new
        authorize! :create, Archive::DocumentRecord
      end

      def create
        authorize! :create, Archive::DocumentRecord

        result = Archive::Operation::CreateDocument.new.call(user: current_user, files: params[:files])
        return created(result.value!) if result.success?

        flash.now[:alert] = failure_message(result.failure)
        render :new, status: :unprocessable_entity
      end

      def show
        @document = find_document
        authorize! :read, @document
        response.headers['Cache-Control'] = 'private, no-store'
      end

      def update
        @document = find_document
        authorize! :update, @document

        result = Archive::Operation::UpdateDocument.new.call(document: @document, attributes: document_params)
        return saved if result.success?

        show_form_again(result.failure)
      end

      def destroy
        @document = find_document
        authorize! :destroy, @document

        Archive::Operation::Trash.new.call(document: @document)
        redirect_to archive_documents_path, status: :see_other, notice: 'Dokument przeniesiony do kosza'
      end

      private

      def saved
        redirect_to archive_document_path(@document), status: :see_other, notice: 'Zapisano'
      end

      def created(document)
        redirect_to archive_document_path(document), status: :see_other,
                                                     notice: 'Dokument zapisany. Uzupełnij dane lub dodaj strony.'
      end

      def find_document
        Archive::DocumentRecord.preload(:pages, :contractor, :member).find(params[:id])
      end

      # What the counterparty and contracts cards show for this person (see Archive::LinkingPanel).
      def panel
        @panel ||= Archive::LinkingPanel.new(document: @document, ability: current_ability,
                                             find_party: search_param(:find_party),
                                             find_contract: search_param(:find_contract))
      end

      def search_param(name)
        params[name] if params[name].is_a?(String)
      end

      # The fields exactly as typed, so a form that failed is shown again with the same text. A document in the
      # trash cannot be changed at all, so there is nothing to correct: back to the (read-only) screen.
      def show_form_again(failure)
        return back_to_document(failure) if failure == :trashed

        type, errors = failure
        if type == :invalid
          @errors = errors
        else
          flash.now[:alert] = failure_message(failure)
        end
        @typed = document_params.to_h.symbolize_keys
        render :show, status: :unprocessable_entity
      end

      def back_to_document(failure)
        redirect_to archive_document_path(@document), status: :see_other, alert: failure_message(failure)
      end

      def document_params
        params.fetch(:document, {}).permit(*FIELDS)
      end

      # Only plain values: a nested parameter (q[a]=b) is dropped.
      def filter_params
        params.slice(*FILTERS).permit(*FILTERS).to_h.symbolize_keys
      end

      # The contractor or member a list was narrowed to (a link from their page), shown as a chip.
      def load_active_filter_labels
        @filter_contractor = Settlement::ContractorRecord.find_by(id: @filters[:contractor_id])
        @filter_member = Db::User.find_by(id: @filters[:user_id])
      end
    end
  end
end
