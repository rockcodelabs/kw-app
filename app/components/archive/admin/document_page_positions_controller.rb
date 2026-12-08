# frozen_string_literal: true

module Archive
  module Admin
    # Moves a page one place up or down on the document screen.
    class DocumentPagePositionsController < ::Admin::BaseController
      include FailureMessages

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!

      def update
        document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :update, document

        result = reorder(document)
        flash[:alert] = failure_message(result.failure) if result.failure?
        redirect_to archive_document_path(document), status: :see_other
      end

      private

      def reorder(document)
        Archive::Operation::ReorderPages.new.call(document: document, page_id: params[:page_id],
                                                  direction: params[:direction])
      end
    end
  end
end
