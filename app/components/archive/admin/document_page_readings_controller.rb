# frozen_string_literal: true

module Archive
  module Admin
    # "Odczytaj ponownie" on the card of a page whose text could not be read.
    class DocumentPageReadingsController < ::Admin::BaseController
      include FailureMessages

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!

      def create
        document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :update, document

        result = Archive::Operation::RereadPage.new.call(document: document, page_id: params[:page_id])
        redirect_to archive_document_path(document), status: :see_other, **message(result)
      end

      private

      def message(result)
        return { notice: 'Czytanie tekstu uruchomione. Odśwież ekran za chwilę.' } if result.success?

        { alert: failure_message(result.failure) }
      end
    end
  end
end
