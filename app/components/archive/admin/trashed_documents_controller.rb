# frozen_string_literal: true

module Archive
  module Admin
    # The "Usunięte" list and what can be done with a document in the trash: restore it (update) or remove it for good
    # (destroy: the row, the pages and their stored files). Moving a document to the trash is the `destroy` of
    # DocumentsController. Only office_king and admin may do any of it (Ability: the office cannot destroy).
    class TrashedDocumentsController < ::Admin::BaseController
      include FailureMessages

      PER_PAGE = 20

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!

      def index
        authorize! :destroy, Archive::DocumentRecord

        @documents = Archive::DocumentRecord.trashed.preload(:pages, :contractor, :member)
                                            .order(deleted_at: :desc, id: :desc).page(params[:page]).per(PER_PAGE)
        response.headers['Cache-Control'] = 'private, no-store'
      end

      def update
        document = find_document
        Archive::Operation::Restore.new.call(document: document)
        redirect_to archive_document_path(document), status: :see_other, notice: 'Dokument przywrócony'
      end

      def destroy
        document = find_document
        result = Archive::Operation::Purge.new.call(document: document)
        if result.success?
          redirect_to archive_trashed_documents_path, status: :see_other, notice: 'Dokument usunięty na stałe'
        else
          redirect_to archive_document_path(document), status: :see_other, alert: failure_message(result.failure)
        end
      end

      private

      def find_document
        Archive::DocumentRecord.find(params[:id]).tap { |document| authorize! :destroy, document }
      end
    end
  end
end
