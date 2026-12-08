# frozen_string_literal: true

require 'rails_helper'

# The counterparty and contracts cards of the document screen.
RSpec.describe 'Archive::Admin::DocumentsController linking cards', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:king) { create(:user, :with_membership, roles: ['office_king']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }

  def card(body, id)
    body[%r{<section[^>]*id="#{id}".*?</section>}m].to_s
  end

  describe 'the counterparty card' do
    before { sign_in(office) }

    it 'says when nothing is linked' do
      get archive_document_path(document)

      expect(card(response.body, 'document-counterparty')).to include('Brak powiązania')
    end

    it 'shows the linked contractor, with a button to unlink it' do
      document.update!(contractor: create(:settlement_contractor, name: 'ACME Sp. z o.o.'))

      get archive_document_path(document)
      html = card(response.body, 'document-counterparty')

      expect(html).to include('Kontrahent', 'ACME Sp. z o.o.', 'Odepnij')
      expect(html).to include(%(action="#{archive_document_counterparty_path(document)}"))
      expect(html).not_to include('Brak powiązania')
    end

    it 'shows the linked member' do
      document.update!(member: create(:user, first_name: 'Jan', last_name: 'Kowalski'))

      get archive_document_path(document)

      expect(card(response.body, 'document-counterparty')).to include('Członek', 'Jan Kowalski', 'Odepnij')
    end

    it 'suggests contractors and members for the name written on the document, one tap to choose' do
      leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      jan = create(:user, first_name: 'Jan', last_name: 'Leszno')
      document.update!(counterparty_name: 'Urząd Miasta Leszna')

      get archive_document_path(document)
      html = card(response.body, 'document-counterparty')

      expect(html).to include('Podpowiedzi dla: Urząd Miasta Leszna', 'Urząd Miasta Leszno', 'Jan Leszno')
      expect(html.scan(%(name="contractor_id" value="#{leszno.id}")).size).to eq(1)
      expect(html.scan(%(name="user_id" value="#{jan.id}")).size).to eq(1)
      expect(html).to include('Wybierz')
    end

    it 'does not suggest anything without a name on the document' do
      create(:settlement_contractor, name: 'ACME')

      get archive_document_path(document)

      expect(card(response.body, 'document-counterparty')).not_to include('Podpowiedzi')
    end

    it 'has a search box that finds contractors and members' do
      acme = create(:settlement_contractor, name: 'ACME Sp. z o.o.')

      get archive_document_path(document), params: { find_party: 'acme' }
      html = card(response.body, 'document-counterparty')

      expect(html).to include('value="acme"', 'ACME Sp. z o.o.', 'Wybierz')
      expect(html).to include(%(name="contractor_id" value="#{acme.id}"))
    end

    it 'says when the search finds nothing' do
      get archive_document_path(document), params: { find_party: 'zzzz' }

      expect(card(response.body, 'document-counterparty')).to include('Nic nie znaleziono')
    end

    it 'has a plain search form, so it works without scripts' do
      get archive_document_path(document)
      html = card(response.body, 'document-counterparty')

      expect(html).to include('method="get"', %(action="#{archive_document_path(document)}"), 'name="find_party"')
    end

    it 'escapes names' do
      create(:settlement_contractor, name: '<script>alert(1)</script> Firma')

      get archive_document_path(document), params: { find_party: 'firma' }

      expect(response.body).not_to include('<script>alert(1)</script>')
      expect(response.body).to include('&lt;script&gt;alert(1)&lt;/script&gt; Firma')
    end
  end

  describe 'the contracts card' do
    let!(:own) { create(:settlement_contract, creator: office, title: 'Moje rozliczenie', internal_number: 12) }
    let!(:foreign) do
      create(:settlement_contract, title: 'Cudze rozliczenie', internal_number: 13,
                                   contractor: create(:settlement_contractor, name: 'Obca Firma'))
    end

    it 'says when nothing is linked' do
      sign_in(office)

      get archive_document_path(document)

      expect(card(response.body, 'document-contracts')).to include('Brak powiązanych rozliczeń')
    end

    context 'when signed in as the office' do
      before do
        sign_in(office)
        create(:archive_document_contract, document: document, contract: own)
        create(:archive_document_contract, document: document, contract: foreign)
      end

      it 'shows the contracts the office may read, with number, title and contractor' do
        get archive_document_path(document)
        html = card(response.body, 'document-contracts')

        expect(html).to include(own.number, 'Moje rozliczenie')
        expect(html).to include(%(action="#{archive_document_contract_link_path(document, own)}"))
        expect(html).to include('Odepnij')
      end

      it 'does not show what it may not read, only that more exist' do
        get archive_document_path(document)
        html = card(response.body, 'document-contracts')

        expect(html).not_to include('Cudze rozliczenie', 'Obca Firma')
        expect(html).not_to include(archive_document_contract_link_path(document, foreign))
        expect(html).to include('Jeszcze 1 rozliczenie, do którego nie masz dostępu')
      end

      it 'offers a search that finds only its own contracts' do
        get archive_document_path(document), params: { find_contract: 'rozliczenie' }
        html = card(response.body, 'document-contracts')

        expect(html).to include('name="find_contract"', 'value="rozliczenie"')
        expect(html).not_to include('Cudze rozliczenie')
      end
    end

    context 'when signed in as the office king' do
      before do
        sign_in(king)
        create(:archive_document_contract, document: document, contract: own)
      end

      it 'shows every linked contract and no hidden count' do
        create(:archive_document_contract, document: document, contract: foreign)

        get archive_document_path(document)
        html = card(response.body, 'document-contracts')

        expect(html).to include('Moje rozliczenie', 'Cudze rozliczenie', 'Obca Firma')
        expect(html).not_to include('nie masz dostępu')
      end

      it 'finds contracts by number, title or contractor and offers to link the ones not linked yet' do
        get archive_document_path(document), params: { find_contract: 'obca' }
        html = card(response.body, 'document-contracts')

        expect(html).to include('Cudze rozliczenie', 'Powiąż')
        expect(html).to include(%(action="#{archive_document_contract_link_path(document, foreign)}"))
        expect(html).to include('value="put"')
      end

      it 'does not offer the contracts that are already linked' do
        get archive_document_path(document), params: { find_contract: 'moje' }

        expect(card(response.body, 'document-contracts')).to include('Nic nie znaleziono')
      end

      it 'finds a contract by its printed number' do
        get archive_document_path(document), params: { find_contract: foreign.number }

        expect(card(response.body, 'document-contracts')).to include('Cudze rozliczenie')
      end
    end

    it 'hides the search from a person who may read no contract at all' do
      stranger = create(:user, :with_membership, roles: ['office'])
      sign_in(stranger)

      get archive_document_path(document)
      html = card(response.body, 'document-contracts')

      expect(html).not_to include('name="find_contract"')
      expect(html).to include('Nie masz dostępu do żadnych rozliczeń')
    end
  end

  describe 'a document in the trash' do
    before do
      document.update!(deleted_at: Time.current, contractor: create(:settlement_contractor, name: 'ACME'))
      create(:archive_document_contract, document: document, contract: create(:settlement_contract, title: 'Rozl'))
      sign_in(king)
    end

    it 'shows both cards read-only: no buttons, no search' do
      get archive_document_path(document)

      %w[document-counterparty document-contracts].each do |id|
        html = card(response.body, id)
        expect(html).to be_present
        expect(html).not_to include('<button', 'type="submit"', 'name="find_party"', 'name="find_contract"')
      end
      expect(card(response.body, 'document-counterparty')).to include('ACME')
      expect(card(response.body, 'document-contracts')).to include('Rozl')
    end
  end
end
