# frozen_string_literal: true

require 'rails_helper'

# Adding a document (the phone flow) and the document screen with its fields. The list is in
# documents_controller_spec.rb, the page actions in document_pages_controller_spec.rb.
RSpec.describe 'Archive::Admin::DocumentsController add and edit', type: :request do
  # See documents_controller_spec: the dev container reports every stylesheet as not precompiled.
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
  end

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło', author: 'Anna Nowak', kind: :agreement) }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  shared_examples 'refused to people without access' do |request|
    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first}" do
        sign_in_with(roles)

        instance_exec(&request)

        expect(response).to have_http_status(:found)
        expect(Archive::DocumentRecord.count).to eq(expected_count)
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      instance_exec(&request)

      expect(response).to be_redirect
      expect(response.location).to include('/users/sign_in')
      expect(Archive::DocumentRecord.count).to eq(expected_count)
    end
  end

  describe 'GET /archiwum/dokumenty/nowy' do
    it 'is routed in Polish' do
      expect(new_archive_document_path).to eq('/archiwum/dokumenty/nowy')
    end

    %w[office office_king admin].each do |role|
      it "shows the add form to the #{role} role" do
        sign_in_with([role])

        get new_archive_document_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Dodaj dokument')
      end
    end

    it 'offers a big photo button that works on iPhone and Android (camera, gallery or files)' do
      sign_in_with(%w[office])

      get new_archive_document_path
      body = response.body

      expect(body).to include('enctype="multipart/form-data"')
      expect(body).to include(%(action="#{archive_documents_path}"))
      expect(body).to match(/<input[^>]*name="files\[\]"[^>]*>/)
      input = body[/<input[^>]*name="files\[\]"[^>]*>/]
      expect(input).to include('type="file"', 'multiple', 'accept="image/*,application/pdf"', 'data-autosubmit')
      expect(input).not_to include('capture')
      expect(body).to include('Zrób zdjęcie')
    end

    it 'has a plain save button too, for when scripts are off' do
      sign_in_with(%w[office])

      get new_archive_document_path

      expect(response.body).to match(/<input[^>]*type="submit"[^>]*value="Zapisz"/)
    end

    context 'without access' do
      let(:expected_count) { 0 }

      include_examples 'refused to people without access', -> { get new_archive_document_path }
    end
  end

  describe 'POST /archiwum/dokumenty (add a document from photos)' do
    before { sign_in(office) }

    it 'creates the document with the photo as its first page and opens the document screen' do
      expect { post archive_documents_path, params: { files: [image_upload] } }
        .to change(Archive::DocumentRecord, :count).by(1).and change(Archive::PageRecord, :count).by(1)

      document = Archive::DocumentRecord.last
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(archive_document_path(document))
      expect(document.created_by).to eq(office)
      expect([document.title, document.kind, document.contractor_id, document.user_id]).to all(be_nil)
    end

    it 'welcomes the person on the document screen' do
      post archive_documents_path, params: { files: [image_upload] }
      follow_redirect!

      expect(response.body).to include('Dokument zapisany')
    end

    it 'takes several photos picked from the gallery at once' do
      post archive_documents_path, params: { files: [image_upload, image_upload, pdf_upload] }

      expect(Archive::DocumentRecord.last.pages.map(&:position)).to eq([1, 2, 3])
    end

    it 'stores the photos in the private page folder' do
      post archive_documents_path, params: { files: [image_upload] }

      expect(Archive::PageRecord.last.file.path).to include('/archive/pages/')
    end

    it 'ignores any other field in the request (a document starts empty)' do
      post archive_documents_path, params: { files: [image_upload], title: 'Podrobiony', created_by_id: 999,
                                             deleted_at: '2026-01-01', document: { title: 'X' } }

      document = Archive::DocumentRecord.last
      expect([document.title, document.deleted_at]).to all(be_nil)
      expect(document.created_by).to eq(office)
    end

    it 'asks for a file when none was chosen' do
      expect { post archive_documents_path }.not_to change(Archive::DocumentRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Wybierz zdjęcie lub plik PDF')
      expect(response.body).to include('Dodaj dokument')
    end

    it 'ignores empty file fields and plain text sent as a file' do
      expect { post archive_documents_path, params: { files: ['', 'tekst'] } }
        .not_to change(Archive::DocumentRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'says which files are allowed and creates nothing when a file is not allowed' do
      expect { post archive_documents_path, params: { files: [image_upload, svg_upload] } }
        .not_to change(Archive::DocumentRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Nie można dodać tego pliku', 'JPG, PNG, WebP lub HEIC', '15 MB')
      expect(stored_page_files).to be_empty
    end

    it 'takes at most 20 pages' do
      expect { post archive_documents_path, params: { files: Array.new(21) { image_upload } } }
        .not_to change(Archive::DocumentRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('najwyżej 20 stron')
    end
  end

  describe 'POST /archiwum/dokumenty without access' do
    let(:expected_count) { 0 }

    include_examples 'refused to people without access',
                     -> { post archive_documents_path, params: { files: [image_upload] } }
  end

  describe 'GET /archiwum/dokumenty/:id (the document screen)' do
    it 'is routed in Polish' do
      expect(archive_document_path(document)).to eq("/archiwum/dokumenty/#{document.id}")
    end

    %w[office office_king admin].each do |role|
      it "shows the document to the #{role} role" do
        sign_in_with([role])

        get archive_document_path(document)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Umowa o dzieło')
      end
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'is never cached' do
        get archive_document_path(document)

        expect(response.headers['Cache-Control']).to include('no-store')
      end

      it 'links back to the list' do
        get archive_document_path(document)

        expect(response.body).to include(%(href="#{archive_documents_path}"))
      end

      it 'shows the fields in a form that updates the document' do
        document.update!(internal_number: 'KW/12/2026', external_number: 'UM/7/2026', counterparty_name: 'ACME',
                         document_date: Date.new(2026, 3, 12))

        get archive_document_path(document)
        body = response.body

        expect(body).to include(%(action="#{archive_document_path(document)}"))
        expect(body).to include('name="_method"', 'value="patch"')
        expect(body).to match(/<input[^>]*name="document\[title\]"[^>]*value="Umowa o dzieło"/)
        expect(body).to match(/<input[^>]*name="document\[author\]"[^>]*value="Anna Nowak"/)
        expect(body).to match(%r{<input[^>]*name="document\[internal_number\]"[^>]*value="KW/12/2026"})
        expect(body).to match(%r{<input[^>]*name="document\[external_number\]"[^>]*value="UM/7/2026"})
        expect(body).to match(/<input[^>]*name="document\[counterparty_name\]"[^>]*value="ACME"/)
        expect(body).to match(/<input[^>]*type="date"[^>]*name="document\[document_date\]"[^>]*value="2026-03-12"/)
        expect(body).to match(%r{<option selected="selected" value="agreement">Umowa</option>})
        expect(body).to include('<option value="letter">Pismo</option>')
      end

      it 'escapes what is written on the document' do
        document.update!(title: '"><script>alert(1)</script>')

        get archive_document_path(document)

        expect(response.body).not_to include('<script>alert(1)</script>')
        expect(response.body).to include('&lt;script&gt;alert(1)&lt;/script&gt;')
      end

      it 'shows a quick capture without a title as such' do
        quick = create(:archive_document, title: nil)

        get archive_document_path(quick)

        expect(response.body).to include('Bez tytułu')
      end

      describe 'the pages' do
        let!(:first) { create(:archive_page, document: document, position: 1) }
        let!(:second) { create(:archive_page, document: document, position: 2) }
        let!(:third) { create(:archive_page, document: document, position: 3) }

        before { get archive_document_path(document) }

        it 'numbers the pages and shows a thumbnail of each through the private endpoint' do
          body = response.body

          expect(body).to include('Strony (3)', 'Strona 1', 'Strona 2', 'Strona 3')
          [first, second, third].each do |page|
            expect(body).to include(%(src="#{archive_document_page_file_path(document, page, version: 'thumb')}"))
            expect(body).to include(%(href="#{archive_document_page_file_path(document, page)}"))
          end
        end

        it 'never links a stored file directly' do
          expect(response.body).not_to include('storage.waw.cloud.ovh.net')
          expect(response.body).not_to include('tmp/test_uploads')
          stored_names = Archive::PageRecord.pluck(:file)
        expect(stored_names).not_to be_empty
        stored_names.each { |name| expect(response.body).not_to include(name) }
        end

        it 'offers move up and down where they make sense: not up for the first page, not down for the last' do
          body = response.body
          expect(body).to include(%(action="#{archive_document_page_position_path(document, first)}"))
          up = ->(page) { body.scan(/action="#{Regexp.escape(archive_document_page_position_path(document, page))}"/).size }

          expect(up.call(first)).to eq(1)  # only down
          expect(up.call(second)).to eq(2) # up and down
          expect(up.call(third)).to eq(1)  # only up
          expect(body.scan('value="up"').size).to eq(2)
          expect(body.scan('value="down"').size).to eq(2)
        end

        it 'asks before a page is removed' do
          expect(response.body).to include(%(action="#{archive_document_page_path(document, second)}"))
          expect(response.body).to include('data-confirm=')
        end

        it 'has the add-pages form' do
          body = response.body

          expect(body).to include(%(action="#{archive_document_pages_path(document)}"))
          expect(body).to include('Dodaj stronę')
          expect(body).to match(%r{<input[^>]*name="files\[\]"[^>]*accept="image/\*,application/pdf"})
        end
      end

      it 'shows a PDF page as a download, without a thumbnail' do
        pdf = create(:archive_page, document: document)
        pdf.update_columns(content_type: 'application/pdf')

        get archive_document_path(document)

        expect(response.body).to include('Pobierz PDF', %(href="#{archive_document_page_file_path(document, pdf)}"))
        expect(response.body).not_to include('version=thumb')
      end

      it 'says so when there are no pages yet' do
        get archive_document_path(document)

        expect(response.body).to include('Strony (0)', 'Brak stron')
      end

      it 'redirects with a message for a document that does not exist' do
        get archive_document_path(id: 0)

        expect(response).to have_http_status(:found)
      end

      it 'refuses a document in the trash' do
        document.update!(deleted_at: Time.current)

        get archive_document_path(document)

        expect(response).to have_http_status(:found)
        expect(response.body).not_to include('Umowa o dzieło')
      end
    end

    %w[office_king admin].each do |role|
      it "shows a document in the trash to #{role} read-only, with a notice" do
        document.update!(deleted_at: Time.current)
        create(:archive_page, document: document)
        sign_in_with([role])

        get archive_document_path(document)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Ten dokument jest w koszu', 'Umowa o dzieło')
        expect(response.body).not_to include(%(action="#{archive_document_path(document)}"))
        expect(response.body).not_to include('Usuń stronę')
        expect(response.body).not_to include('Dodaj stronę')
      end
    end

    context 'without access' do
      let(:expected_count) { 1 }

      before { document }

      include_examples 'refused to people without access', -> { get archive_document_path(document) }
    end
  end

  describe 'PATCH /archiwum/dokumenty/:id (change the fields)' do
    let(:attributes) do
      { kind: 'letter', title: '  Pismo w sprawie dotacji ', author: 'Urząd Miasta', counterparty_name: 'Leszno',
        internal_number: 'KW/3/2026', external_number: 'BPiNW.1431.72.2026.PJ', document_date: '2026-04-29' }
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'saves the fields and goes back to the document screen' do
        patch archive_document_path(document), params: { document: attributes }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(document.reload).to have_attributes(
          kind: 'letter', title: 'Pismo w sprawie dotacji', author: 'Urząd Miasta', counterparty_name: 'Leszno',
          internal_number: 'KW/3/2026', external_number: 'BPiNW.1431.72.2026.PJ', document_date: Date.new(2026, 4, 29)
        )
      end

      it 'confirms the save' do
        patch archive_document_path(document), params: { document: attributes }
        follow_redirect!

        expect(response.body).to include('Zapisano')
      end

      it 'clears a field that is sent blank' do
        patch archive_document_path(document), params: { document: { author: '', kind: '', document_date: '' } }

        expect(document.reload).to have_attributes(author: nil, kind: nil, document_date: nil, title: 'Umowa o dzieło')
      end

      it 'records who changed the document' do
        PaperTrail.request(whodunnit: office.id.to_s, enabled: true) do
          patch archive_document_path(document), params: { document: { title: 'Nowy tytuł' } }
        end

        expect(document.versions.last.whodunnit).to eq(office.id.to_s)
      end

      describe 'with a wrong value' do
        before do
          patch archive_document_path(document),
                params: { document: { title: 'Wpisany tytuł', kind: 'invoice', document_date: 'jutro',
                                      internal_number: 'x' * 101 } }
        end

        it 'shows the document screen again with the errors and saves nothing' do
          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.body).to include('nieznany rodzaj dokumentu', 'musi być poprawną datą', 'maksymalnie 100 znaków')
          expect(document.reload.title).to eq('Umowa o dzieło')
        end

        it 'keeps what was typed, so nobody has to type it again' do
          expect(response.body).to match(/<input[^>]*name="document\[title\]"[^>]*value="Wpisany tytuł"/)
        end

        it 'marks the fields with an error for screen readers' do
          expect(response.body).to include('aria-invalid="true"')
          expect(response.body).to include('role="alert"')
        end
      end

      it 'cannot change the creator, the trash flag, the id or the links (those have their own screens)' do
        other = create(:user)
        contractor = create(:settlement_contractor)

        patch archive_document_path(document),
              params: { document: { title: 'X', created_by_id: other.id, deleted_at: '2026-01-01', id: 999,
                                    contractor_id: contractor.id, user_id: other.id } }

        expect(document.reload).to have_attributes(title: 'X', deleted_at: nil, contractor_id: nil, user_id: nil)
        expect(document.created_by_id).not_to eq(other.id)
      end

      it 'does not fail without any field' do
        patch archive_document_path(document)

        expect(response).to have_http_status(:see_other)
      end

      it 'refuses a document in the trash' do
        document.update!(deleted_at: Time.current)

        patch archive_document_path(document), params: { document: { title: 'Zmiana' } }

        expect(response).to have_http_status(:found)
        expect(document.reload.title).to eq('Umowa o dzieło')
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot be changed" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        patch archive_document_path(document), params: { document: { title: 'Zmiana' } }
        follow_redirect!

        expect(document.reload.title).to eq('Umowa o dzieło')
        expect(response.body).to include('Dokument jest w koszu')
      end
    end

    context 'without access' do
      let(:expected_count) { 1 }

      before { document }

      include_examples 'refused to people without access', -> { patch archive_document_path(document), params: { document: { title: 'Zmiana' } } }

      it 'leaves the title alone' do
        sign_in_with(%w[marketing])

        patch archive_document_path(document), params: { document: { title: 'Zmiana' } }

        expect(document.reload.title).to eq('Umowa o dzieło')
      end
    end
  end
end
