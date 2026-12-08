# frozen_string_literal: true

module Archive
  module Admin
    # Adds pages to, and removes pages from, a document (the buttons on the document screen). Each action goes back
    # to the document screen with a message.
    class DocumentPagesController < ::Admin::BaseController
      include FailureMessages

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_document

      def create
        result = Archive::Operation::AddPages.new.call(document: @document, files: params[:files])
        return back(notice: "Dodano strony: #{result.value!.size}") if result.success?

        back(alert: failure_message(result.failure))
      end

      def destroy
        result = Archive::Operation::RemovePage.new.call(document: @document, page_id: params[:id])
        return back(notice: 'Usunięto stronę') if result.success?

        back(alert: failure_message(result.failure))
      end

      private

      def load_document
        @document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :update, @document
      end

      def back(flash_options)
        redirect_to archive_document_path(@document), status: :see_other, **flash_options
      end
    end
  end
end
