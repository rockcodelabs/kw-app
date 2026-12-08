# frozen_string_literal: true

module Archive
  module Admin
    # Authorized, streamed download of one archive page. The files live in a private container, so they are never
    # linked directly: every view uses this endpoint (docs/DOCUMENT_ARCHIVE_PLAN.md 4.3).
    class DocumentFilesController < ::Admin::BaseController
      VERSIONS = %w[thumb].freeze

      before_action :authenticate_user!

      def show
        page = authorized_page
        result = Archive::FileStore.new.read(page, version: params[:version].presence_in(VERSIONS))
        return send_page(result.value!) if result.success?

        head(result.failure == :not_found ? :not_found : :service_unavailable)
      end

      private

      def authorized_page
        document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :read, document
        document.pages.find(params[:page_id])
      end

      # PDFs are downloaded, not displayed in the app's origin; images are shown inline.
      def send_page(file)
        inline = file[:content_type].start_with?('image/')
        send_data(file[:data], type: file[:content_type], filename: file[:filename],
                               disposition: inline ? 'inline' : 'attachment')
        response.headers['Cache-Control'] = 'private, no-store'
        response.headers['Content-Security-Policy'] = "default-src 'none'; img-src 'self' data:; sandbox"
      end
    end
  end
end
