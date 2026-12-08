# frozen_string_literal: true

require 'rails_helper'

# The read-only "Dokumenty w archiwum" lists on the settlement contract page and on the contractor page. Those pages
# use the full application layout, which needs a JavaScript runtime and the precompiled assets; this dev container has
# neither (CI does), so the script and style tags are stubbed here.
RSpec.describe 'Archive documents on the contract and contractor pages', type: :request do
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    allow_any_instance_of(ActionView::Base).to receive(:javascript_include_tag).and_return('')
  end

  let(:king) { create(:user, :with_membership, :with_profile, roles: ['office_king']) }
  let(:contractor) { create(:settlement_contractor, name: 'ACME Sp. z o.o.') }
  let(:contract) { create(:settlement_contract, contractor: contractor, title: 'Rozliczenie szkolenia') }

  describe 'the settlement contract page' do
    let!(:agreement) do
      create(:archive_document, :agreement, title: 'Umowa o dzieło', document_date: Date.new(2026, 3, 2))
    end
    let!(:annex) { create(:archive_document, :letter, title: 'Aneks do umowy', document_date: Date.new(2026, 4, 1)) }

    before do
      [agreement, annex].each { |document| create(:archive_document_contract, document: document, contract: contract) }
      create(:archive_document, :trashed, title: 'Dokument w koszu').tap do |document|
        create(:archive_document_contract, document: document, contract: contract)
      end
    end

    it 'lists the linked documents for someone who may open the archive, newest first, with a link each' do
      sign_in(king)

      get admin_contract_path(contract)
      body = response.body

      expect(response).to have_http_status(:ok)
      expect(body).to include('Dokumenty w archiwum')
      expect(body).to include(%(href="#{archive_document_path(agreement)}"), 'Umowa o dzieło', '02.03.2026')
      expect(body).to include(%(href="#{archive_document_path(annex)}"), 'Aneks do umowy')
      expect(body.index('Aneks do umowy')).to be < body.index('Umowa o dzieło')
    end

    it 'does not list documents in the trash' do
      sign_in(king)

      get admin_contract_path(contract)

      expect(response.body).not_to include('Dokument w koszu')
    end

    it 'shows nothing about the archive to someone who may read contracts but not the archive' do
      sign_in(create(:user, :with_membership, :with_profile, roles: ['financial_management']))

      get admin_contract_path(contract)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Rozliczenie szkolenia')
      expect(response.body).not_to include('Dokumenty w archiwum', 'Umowa o dzieło')
    end

    it 'has no archive section when no document is linked' do
      sign_in(king)

      get admin_contract_path(create(:settlement_contract))

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Dokumenty w archiwum')
    end
  end

  describe 'the contractor page' do
    let!(:document) { create(:archive_document, :agreement, title: 'Umowa z ACME', contractor: contractor) }

    before { create(:archive_document, :trashed, title: 'Usunięta umowa', contractor: contractor) }

    it 'lists the documents of the contractor with a link to all of them in the archive' do
      sign_in(create(:user, :with_membership, :with_profile, roles: ['office']))

      get admin_contractor_path(contractor)
      body = response.body

      expect(response).to have_http_status(:ok)
      expect(body).to include('Dokumenty w archiwum', 'Umowa z ACME')
      expect(body).to include(%(href="#{archive_document_path(document)}"))
      expect(body).to include(%(href="#{archive_documents_path(contractor_id: contractor.id)}"))
      expect(body).not_to include('Usunięta umowa')
    end

    it 'shows nothing about the archive to someone who manages contractors but may not open the archive' do
      sign_in(create(:user, :with_membership, :with_profile, roles: ['marketing']))

      get admin_contractor_path(contractor)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('ACME Sp. z o.o.')
      expect(response.body).not_to include('Dokumenty w archiwum', 'Umowa z ACME')
    end

    it 'has no archive section for a contractor without documents' do
      sign_in(create(:user, :with_membership, :with_profile, roles: ['office']))

      get admin_contractor_path(create(:settlement_contractor, name: 'Bez dokumentów'))

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('Dokumenty w archiwum')
    end
  end
end
