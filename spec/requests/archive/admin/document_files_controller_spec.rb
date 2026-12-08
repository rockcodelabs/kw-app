# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Archive::Admin::DocumentFilesController', type: :request do
  let(:document) { create(:archive_document) }
  let(:page) { create(:archive_page, document: document).reload }
  let(:path) { archive_document_page_file_path(document, page) }

  after { page.file.remove! }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  shared_examples 'a rejected request' do
    it 'does not serve the file' do
      get path

      expect(response).to have_http_status(:found)
      expect(response.media_type).not_to eq('image/jpeg')
    end
  end

  describe 'GET /archiwum/dokumenty/:document_id/strony/:page_id/plik' do
    it 'routes under the Polish path' do
      expect(path).to eq("/archiwum/dokumenty/#{document.id}/strony/#{page.id}/plik")
    end

    context 'when signed in as the office' do
      before { sign_in_with(%w[office]) }

      it 'sends the page as an inline JPEG' do
        get path

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq('image/jpeg')
        expect(response.body.b).to eq(File.binread(page.file.path))
        expect(response.headers['Content-Disposition']).to start_with('inline')
      end

      it 'is never cached and cannot be sniffed or scripted' do
        get path

        expect(response.headers['Cache-Control']).to include('no-store')
        expect(response.headers['Cache-Control']).to include('private')
        expect(response.headers['X-Content-Type-Options']).to eq('nosniff')
        expect(response.headers['Content-Security-Policy']).to include('sandbox')
      end

      it 'sends the thumbnail when asked for it' do
        get path, params: { version: 'thumb' }

        expect(response.body.b).to eq(File.binread(page.file.thumb.path))
      end

      it 'ignores an unknown version and sends the original' do
        get path, params: { version: '../../etc/passwd' }

        expect(response.body.b).to eq(File.binread(page.file.path))
      end

      it 'sends a PDF page as a download, not inline' do
        pdf_file = Tempfile.new(['letter', '.pdf'])
        pdf_file.write("%PDF-1.4\n%%EOF\n")
        pdf_file.close
        pdf = Rack::Test::UploadedFile.new(pdf_file.path, 'application/pdf')
        pdf_page = create(:archive_page, document: document, file: pdf).reload

        get archive_document_page_file_path(document, pdf_page)

        expect(response.media_type).to eq('application/pdf')
        expect(response.headers['Content-Disposition']).to start_with('attachment')
      ensure
        pdf_page&.file&.remove!
        pdf_file&.unlink
      end

      it 'does not find a page through another document' do
        other_document = create(:archive_document)

        get archive_document_page_file_path(other_document, page)

        expect(response).to have_http_status(:found)
        expect(response.media_type).not_to eq('image/jpeg')
      end

      it 'is refused for a trashed document' do
        document.update!(deleted_at: Time.current)

        get path

        expect(response).to have_http_status(:found)
        expect(response.media_type).not_to eq('image/jpeg')
      end

      it 'answers 404 when the stored file is gone' do
        FileUtils.rm(page.file.path)

        get path

        expect(response).to have_http_status(:not_found)
      end

      it 'answers 503 when the storage cannot be reached' do
        allow_any_instance_of(Archive::FileStore).to receive(:read).and_return(Dry::Monads::Failure(:storage_error))

        get path

        expect(response).to have_http_status(:service_unavailable)
      end
    end

    %w[office_king admin].each do |role|
      context "when signed in as #{role}" do
        before { sign_in_with([role]) }

        it 'sends the page of an active document' do
          get path

          expect(response).to have_http_status(:ok)
          expect(response.body.b).to eq(File.binread(page.file.path))
        end

        it 'sends the page of a trashed document' do
          document.update!(deleted_at: Time.current)

          get path

          expect(response).to have_http_status(:ok)
        end
      end
    end

    context 'when signed in as a plain member' do
      before { sign_in_with([]) }

      it_behaves_like 'a rejected request'
    end

    %w[marketing library business_courses financial_management secondary_management].each do |role|
      context "when signed in as #{role}" do
        before { sign_in_with([role]) }

        it_behaves_like 'a rejected request'
      end
    end

    context 'when not signed in' do
      it 'redirects to the sign-in page and does not serve the file' do
        get path

        expect(response).to have_http_status(:found)
        expect(response.location).to include('/users/sign_in')
        expect(response.media_type).not_to eq('image/jpeg')
      end
    end
  end
end
