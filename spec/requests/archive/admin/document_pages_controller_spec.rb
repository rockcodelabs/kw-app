# frozen_string_literal: true

require 'rails_helper'

# The page actions on the document screen: add pages, remove a page, move a page up or down.
RSpec.describe 'Archive::Admin::DocumentPages', type: :request do
  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let!(:first) { create(:archive_page, document: document, position: 1) }
  let!(:second) { create(:archive_page, document: document, position: 2) }
  let!(:third) { create(:archive_page, document: document, position: 3) }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def order
    document.reload.pages.map(&:id)
  end

  def flash_text
    follow_redirect!
    response.body
  end

  shared_examples 'refused to people without access' do |request|
    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first}" do
        sign_in_with(roles)

        instance_exec(&request)

        expect(response).to have_http_status(:found)
        expect(document.reload.pages.map(&:id)).to eq([first.id, second.id, third.id])
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      instance_exec(&request)

      expect(response).to be_redirect
      expect(response.location).to include('/users/sign_in')
      expect(document.reload.pages.count).to eq(3)
    end

    it 'does nothing on a document in the trash for the office' do
      document.update!(deleted_at: Time.current)
      sign_in(office)

      instance_exec(&request)

      expect(response).to have_http_status(:found)
      expect(document.reload.pages.count).to eq(3)
    end
  end

  describe 'POST /archiwum/dokumenty/:document_id/strony (add pages)' do
    before do
      # Used by the follow-up page; the dev container reports every stylesheet as not precompiled.
      allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    end

    it 'is routed in Polish' do
      expect(archive_document_pages_path(document)).to eq("/archiwum/dokumenty/#{document.id}/strony")
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'adds the photo after the existing pages and goes back to the document' do
        expect { post archive_document_pages_path(document), params: { files: [image_upload] } }
          .to change { document.pages.count }.by(1)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(document.reload.pages.map(&:position)).to eq([1, 2, 3, 4])
      end

      it 'confirms how many pages were added' do
        post archive_document_pages_path(document), params: { files: [image_upload, pdf_upload] }

        expect(flash_text).to include('Dodano strony: 2')
      end

      it 'takes several photos picked from the gallery at once' do
        post archive_document_pages_path(document), params: { files: [image_upload, image_upload] }

        expect(document.reload.pages.count).to eq(5)
      end

      it 'asks for a file when none was chosen' do
        post archive_document_pages_path(document)

        expect(response).to have_http_status(:see_other)
        expect(flash_text).to include('Wybierz zdjęcie lub plik PDF')
        expect(document.reload.pages.count).to eq(3)
      end

      it 'explains which files are allowed and adds none when one is not allowed' do
        post archive_document_pages_path(document), params: { files: [image_upload, svg_upload] }

        expect(document.reload.pages.count).to eq(3)
        expect(flash_text).to include('Nie można dodać tego pliku', 'JPG, PNG, WebP lub HEIC', '15 MB')
      end

      it 'says how many more pages fit when there are too many' do
        create_list(:archive_page, 16, document: document)

        post archive_document_pages_path(document), params: { files: [image_upload, image_upload] }

        expect(document.reload.pages.count).to eq(19)
        expect(flash_text).to include('najwyżej 20 stron', 'jeszcze 1')
      end

      it 'says that the document is full' do
        create_list(:archive_page, 17, document: document)

        post archive_document_pages_path(document), params: { files: [image_upload] }

        expect(flash_text).to include('najwyżej 20 stron', 'nie można dodać więcej')
      end

      it 'redirects for a document that does not exist' do
        post archive_document_pages_path(document_id: 0), params: { files: [image_upload] }

        expect(response).to have_http_status(:found)
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot get pages" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        post archive_document_pages_path(document), params: { files: [image_upload] }

        expect(document.reload.pages.count).to eq(3)
        expect(flash_text).to include('Dokument jest w koszu')
      end
    end

    context 'without access' do
      include_examples 'refused to people without access', -> { post archive_document_pages_path(document), params: { files: [image_upload] } }
    end
  end

  describe 'DELETE /archiwum/dokumenty/:document_id/strony/:id (remove a page)' do
    before do
      allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    end

    it 'is routed in Polish' do
      expect(archive_document_page_path(document, second)).to eq("/archiwum/dokumenty/#{document.id}/strony/#{second.id}")
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'removes the page and its stored file and closes the gap' do
        path = second.reload.file.path

        expect { delete archive_document_page_path(document, second) }.to change { document.pages.count }.by(-1)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(order).to eq([first.id, third.id])
        expect(document.pages.map(&:position)).to eq([1, 2])
        expect(File).not_to exist(path)
      end

      it 'confirms the removal' do
        delete archive_document_page_path(document, second)

        expect(flash_text).to include('Usunięto stronę')
      end

      it 'does not find a page of another document' do
        foreign = create(:archive_page)

        delete archive_document_page_path(document, foreign)

        expect(Archive::PageRecord.exists?(foreign.id)).to be(true)
        expect(flash_text).to include('Nie ma takiej strony')
      end

      it 'does not fail for a page that does not exist' do
        delete archive_document_page_path(document, id: 0)

        expect(response).to have_http_status(:see_other)
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot lose pages" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        delete archive_document_page_path(document, second)

        expect(document.reload.pages.count).to eq(3)
        expect(flash_text).to include('Dokument jest w koszu')
      end
    end

    context 'without access' do
      include_examples 'refused to people without access', -> { delete archive_document_page_path(document, second) }
    end
  end

  describe 'PATCH /archiwum/dokumenty/:document_id/strony/:page_id/pozycja (move a page)' do
    before do
      allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    end

    it 'is routed in Polish' do
      expect(archive_document_page_position_path(document, second))
        .to eq("/archiwum/dokumenty/#{document.id}/strony/#{second.id}/pozycja")
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'moves a page up and goes back to the document' do
        patch archive_document_page_position_path(document, second), params: { direction: 'up' }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(order).to eq([second.id, first.id, third.id])
      end

      it 'moves a page down' do
        patch archive_document_page_position_path(document, second), params: { direction: 'down' }

        expect(order).to eq([first.id, third.id, second.id])
      end

      it 'keeps the stored files' do
        path = second.reload.file.path

        patch archive_document_page_position_path(document, second), params: { direction: 'up' }

        expect(File).to exist(path)
      end

      it 'rejects an unknown direction' do
        patch archive_document_page_position_path(document, second), params: { direction: 'left' }

        expect(order).to eq([first.id, second.id, third.id])
        expect(flash_text).to include('Nieprawidłowy kierunek')
      end

      it 'does not find a page of another document' do
        foreign = create(:archive_page)

        patch archive_document_page_position_path(document, foreign), params: { direction: 'up' }

        expect(flash_text).to include('Nie ma takiej strony')
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that the pages of a document in the trash cannot be moved" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        patch archive_document_page_position_path(document, second), params: { direction: 'up' }

        expect(order).to eq([first.id, second.id, third.id])
        expect(flash_text).to include('Dokument jest w koszu')
      end
    end

    context 'without access' do
      include_examples 'refused to people without access', -> { patch archive_document_page_position_path(document, second), params: { direction: 'up' } }
    end
  end
end
