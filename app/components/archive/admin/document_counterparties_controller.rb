# frozen_string_literal: true

module Archive
  module Admin
    # Links a document to a contractor OR a club member (choosing one clears the other), or unlinks it. Each action goes
    # back to the document screen with a message. The name written on the document stays, so suggestions come back
    # after unlinking.
    class DocumentCounterpartiesController < ::Admin::BaseController
      include FailureMessages

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_document

      def update
        attributes = chosen_party
        return back(alert: 'Wybierz kontrahenta lub członka') unless attributes

        result = update_document(attributes)
        return back(notice: "Powiązano z #{party_text}") if result.success?

        back(alert: failure_text(result.failure))
      end

      def destroy
        result = update_document(contractor_id: '', user_id: '')
        return back(notice: 'Usunięto powiązanie') if result.success?

        back(alert: failure_text(result.failure))
      end

      private

      def load_document
        @document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :update, @document
      end

      # Exactly one of the two, as a hash for the operation (the other one is cleared by it).
      def chosen_party
        contractor_id = params[:contractor_id].presence
        user_id = params[:user_id].presence
        if contractor_id && !user_id
          { contractor_id: contractor_id }
        elsif user_id && !contractor_id
          { user_id: user_id }
        end
      end

      def update_document(attributes)
        Archive::Operation::UpdateDocument.new.call(document: @document, attributes: attributes)
      end

      def party_text
        presenter = Archive::DocumentPresenter.new(@document.reload)
        kind = presenter.counterparty_source == :contractor ? 'kontrahentem' : 'członkiem'
        "#{kind}: #{presenter.counterparty_label}"
      end

      def failure_text(failure)
        type, errors = failure
        type == :invalid ? invalid_message(errors) : failure_message(failure)
      end

      def back(flash_options)
        redirect_to archive_document_path(@document), status: :see_other, **flash_options
      end
    end
  end
end
