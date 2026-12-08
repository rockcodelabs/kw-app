# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Archive::Admin::DocumentsController', type: :request do
  # Existing request specs that render a layout fail in this dev container (sprockets reports every stylesheet as
  # "not declared to be precompiled", also for the library). The archive layout compiles fine; skip only that check.
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
  end

  after { FileUtils.rm_rf(Rails.root.join('tmp/test_uploads/archive')) }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  describe 'GET /archiwum/dokumenty (the list)' do
    it 'is also reachable at /archiwum' do
      expect(archive_root_path).to eq('/archiwum')
      expect(archive_documents_path).to eq('/archiwum/dokumenty')
    end

    context 'when not signed in' do
      it 'redirects to the sign-in page' do
        get archive_documents_path

        expect(response).to have_http_status(:found)
        expect(response.location).to include('/users/sign_in')
      end
    end

    context 'without access to the archive' do
      before { create(:archive_document, title: 'Tajna umowa') }

      it 'does not show anything to a plain member' do
        sign_in_with([])
        get archive_documents_path

        expect(response).to have_http_status(:found)
        expect(response.body).not_to include('Tajna umowa')
      end

      %w[marketing library business_courses financial_management secondary_management].each do |role|
        it "does not show anything to the #{role} role" do
          sign_in_with([role])
          get archive_documents_path

          expect(response).to have_http_status(:found)
          expect(response.body).not_to include('Tajna umowa')
        end
      end
    end

    %w[office office_king admin].each do |role|
      context "when signed in as #{role}" do
        before { sign_in_with([role]) }

        it 'shows the list in the archive layout' do
          create(:archive_document, title: 'Umowa o dzieło')

          get archive_documents_path

          expect(response).to have_http_status(:ok)
          expect(response.body).to include('Umowa o dzieło')
          expect(response.body).to include('Archiwum')
          expect(response.body).to include('name="viewport"')
        end
      end
    end

    context 'when signed in as the office' do
      before { sign_in_with(%w[office]) }

      it 'is never cached' do
        get archive_documents_path

        expect(response.headers['Cache-Control']).to include('no-store')
      end

      it 'shows what a person needs to recognise a document' do
        contractor = create(:settlement_contractor, name: 'ACME Sp. z o.o.')
        document = create(:archive_document, :agreement, title: 'Umowa o dzieło', contractor: contractor,
                                                         document_date: Date.new(2026, 3, 2),
                                                         internal_number: 'KW/12/2026', external_number: 'UM/7/2026')
        create(:archive_page, document: document)
        create(:archive_page, document: document)

        get archive_documents_path

        body = response.body
        expect(body).to include('Umowa o dzieło', 'Umowa', 'ACME Sp. z o.o.', '02.03.2026')
        expect(body).to include('Nr KW: KW/12/2026', 'Nr zewn.: UM/7/2026')
        expect(body).to include('2 strony')
      end

      it 'shows the first photo as a thumbnail served through the private download endpoint' do
        document = create(:archive_document)
        page = create(:archive_page, document: document)

        get archive_documents_path

        expect(response.body).to include(%(src="#{archive_document_page_file_path(document, page, version: 'thumb')}"))
        expect(response.body).to include('loading="lazy"')
      end

      it 'links each title to the document screen' do
        document = create(:archive_document, title: 'Umowa o dzieło')

        get archive_documents_path

        expect(response.body).to match(/<a[^>]*href="#{archive_document_path(document)}"[^>]*>\s*Umowa o dzieło/)
      end

      it 'offers to add a document' do
        get archive_documents_path

        expect(response.body).to include(%(href="#{new_archive_document_path}"), 'Dodaj dokument')
      end

      it 'never links a stored file directly' do
        create(:archive_page, document: create(:archive_document))

        get archive_documents_path

        expect(response.body).not_to include('storage.waw.cloud.ovh.net')
        expect(response.body).not_to include('tmp/test_uploads')
        stored_names = Archive::PageRecord.pluck(:file)
        expect(stored_names).not_to be_empty
        stored_names.each { |name| expect(response.body).not_to include(name) }
      end

      it 'shows a PDF-only document without a thumbnail, with its page count' do
        document = create(:archive_document, title: 'Skan z Notatek')
        create(:archive_page, document: document).update_columns(content_type: 'application/pdf')

        get archive_documents_path

        expect(response.body).to include('Skan z Notatek', '1 strona')
        expect(response.body).not_to include('version=thumb')
      end

      it 'shows a quick capture without a title as such' do
        create(:archive_document, title: nil)

        get archive_documents_path

        expect(response.body).to include('Bez tytułu', 'Rodzaj nie ustawiony', 'archive-badge--warning')
      end

      it 'shows the counterparty written on the scan as a hint when nothing is linked' do
        create(:archive_document, counterparty_name: 'Urząd Miasta Leszna')

        get archive_documents_path

        expect(response.body).to include('Urząd Miasta Leszna', '(z dokumentu)', 'archive-badge--warning')
      end

      it 'shows a member as the counterparty' do
        create(:archive_document, member: create(:user, first_name: 'Jan', last_name: 'Kowalski'))

        get archive_documents_path

        expect(response.body).to include('Jan Kowalski')
        expect(response.body).not_to include('archive-badge--warning')
      end

      it 'escapes what is written on a document' do
        create(:archive_document, title: '<script>alert(1)</script>', author: '"><img src=x onerror=alert(2)>')

        get archive_documents_path

        expect(response.body).not_to include('<script>alert(1)</script>')
        expect(response.body).to include('&lt;script&gt;alert(1)&lt;/script&gt;')
        expect(response.body).not_to include('<img src=x onerror')
      end

      it 'does not list documents in the trash' do
        create(:archive_document, title: 'Widoczny')
        create(:archive_document, :trashed, title: 'W koszu')

        get archive_documents_path

        expect(response.body).to include('Widoczny')
        expect(response.body).not_to include('W koszu')
      end

      it 'lists the newest document date first' do
        create(:archive_document, title: 'Starszy', document_date: Date.new(2024, 1, 1))
        create(:archive_document, title: 'Nowszy', document_date: Date.new(2026, 1, 1))

        get archive_documents_path

        expect(response.body.index('Nowszy')).to be < response.body.index('Starszy')
      end

      it 'says so when the archive is empty' do
        get archive_documents_path

        expect(response.body).to include('Nie ma jeszcze żadnych dokumentów')
      end

      it 'says so when nothing matches the search' do
        create(:archive_document, title: 'Umowa')

        get archive_documents_path, params: { q: 'zzzz' }

        expect(response.body).to include('Nic nie znaleziono')
        expect(response.body).not_to include('Nie ma jeszcze żadnych dokumentów')
      end
    end

    describe 'search and filters' do
      before do
        sign_in_with(%w[office])
        acme = create(:settlement_contractor, name: 'ACME')
        create(:archive_document, :agreement, title: 'Umowa o dzieło', contractor: acme,
                                              document_date: Date.new(2026, 3, 12))
        create(:archive_document, :letter, title: 'Pismo w sprawie dotacji', document_date: Date.new(2025, 5, 1))
        create(:archive_document, :agreement, title: 'Umowa wolontariatu', member: create(:user, last_name: 'Kowalski'))
      end

      it 'finds by a word, ignoring case and diacritics' do
        get archive_documents_path, params: { q: 'DZIELO' }

        expect(response.body).to include('Umowa o dzieło')
        expect(response.body).not_to include('Pismo w sprawie dotacji')
      end

      it 'filters by kind' do
        get archive_documents_path, params: { kind: 'letter' }

        expect(response.body).to include('Pismo w sprawie dotacji')
        expect(response.body).not_to include('Umowa o dzieło')
      end

      it 'filters by year' do
        get archive_documents_path, params: { year: '2025' }

        expect(response.body).to include('Pismo w sprawie dotacji')
        expect(response.body).not_to include('Umowa o dzieło')
      end

      it 'filters documents without a contractor or member' do
        get archive_documents_path, params: { unlinked: '1' }

        expect(response.body).to include('Pismo w sprawie dotacji')
        expect(response.body).not_to include('Umowa o dzieło')
        expect(response.body).not_to include('Umowa wolontariatu')
      end

      it 'filters by contractor and shows which filter is on, with a way to clear it' do
        contractor = Settlement::ContractorRecord.find_by!(name: 'ACME')

        get archive_documents_path, params: { contractor_id: contractor.id }

        expect(response.body).to include('Umowa o dzieło')
        expect(response.body).not_to include('Umowa wolontariatu')
        expect(response.body).to include('Kontrahent: ACME')
        expect(response.body).to include(%(href="#{archive_documents_path}"))
      end

      it 'filters by member' do
        member = Db::User.find_by!(last_name: 'Kowalski')

        get archive_documents_path, params: { user_id: member.id }

        expect(response.body).to include('Umowa wolontariatu')
        expect(response.body).not_to include('Umowa o dzieło')
        expect(response.body).to include('Członek:')
      end

      it 'keeps the search in the form and offers the years that exist' do
        get archive_documents_path, params: { q: 'umowa', year: '2026', kind: 'agreement' }

        expect(response.body).to include('value="umowa"')
        expect(response.body).to match(%r{<option selected="selected" value="2026">2026</option>})
        expect(response.body).to include('<option value="2025">2025</option>')
        expect(response.body).not_to include('<option value="2024">')
        expect(response.body).to match(%r{<option selected="selected" value="agreement">Umowy</option>})
      end

      it 'ignores nonsense filter values instead of failing' do
        get archive_documents_path, params: { kind: 'x', year: 'abc', contractor_id: 'z', q: { a: 'b' } }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Umowa o dzieło', 'Pismo w sprawie dotacji')
      end

      it 'shows the number of documents found' do
        get archive_documents_path, params: { kind: 'agreement' }

        expect(response.body).to include('Znaleziono: 2')
      end
    end

    describe 'pagination' do
      before do
        sign_in_with(%w[office])
        create_list(:archive_document, 23)
      end

      it 'shows 20 documents on the first page and the rest on the second' do
        get archive_documents_path

        expect(Nokogiri::HTML(response.body).css('tr.archive-row').size).to eq(20)

        get archive_documents_path, params: { page: 2 }

        expect(Nokogiri::HTML(response.body).css('tr.archive-row').size).to eq(3)
      end

      it 'keeps the search and filters in the page links' do
        get archive_documents_path, params: { q: 'Dokument', kind: '' }

        expect(response.body).to match(/href="[^"]*page=2[^"]*"/)
        expect(response.body.scan(/<a[^>]*href="([^"]*page=2[^"]*)"/).flatten).to all(include('q=Dokument'))
      end

      it 'treats a page number that is not a number as the first page' do
        get archive_documents_path, params: { page: 'abc' }

        expect(response).to have_http_status(:ok)
        expect(Nokogiri::HTML(response.body).css('tr.archive-row').size).to eq(20)
      end
    end

    describe 'queries' do
      before { sign_in_with(%w[office]) }

      def count_queries(&block)
        queries = 0
        counter = ->(*, payload) { queries += 1 unless %w[SCHEMA CACHE].include?(payload[:name]) }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &block)
        queries
      end

      def add_documents(count)
        count.times do
          document = create(:archive_document, :with_contractor)
          create(:archive_page, document: document)
        end
      end

      it 'does not run more queries for more documents' do
        add_documents(2)
        get archive_documents_path
        few = count_queries { get archive_documents_path }

        add_documents(10)
        many = count_queries { get archive_documents_path }

        expect(many).to eq(few)
      end
    end
  end
end
