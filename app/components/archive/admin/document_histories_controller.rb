# frozen_string_literal: true

module Archive
  module Admin
    # Who changed what and when for one document (Archive::DocumentHistory). Whoever may read the document may read
    # its history; a document in the trash only for office_king and admin.
    class DocumentHistoriesController < ::Admin::BaseController
      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!

      def show
        @document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :read, @document

        @entries = Archive::DocumentHistory.new(@document).entries
        response.headers['Cache-Control'] = 'private, no-store'
      end
    end
  end
end
