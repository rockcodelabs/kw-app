# frozen_string_literal: true

require 'rails_helper'

# Linking a document to settlement contracts, one at a time. Decision B: a person can only link, see and unlink the
# contracts they may already read (Ability), and never touches links to contracts they cannot read.
RSpec.describe 'Archive::Admin::DocumentContractLinks', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:king) { create(:user, :with_membership, roles: ['office_king']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let!(:own) { create(:settlement_contract, creator: office, title: 'Moje rozliczenie', internal_number: 12) }
  let!(:foreign) { create(:settlement_contract, title: 'Cudze rozliczenie', internal_number: 13) }
  let(:no_access) { 'Nie ma takiego rozliczenia albo nie masz do niego dostępu' }

  def follow_message
    follow_redirect!
    response.body
  end

  def linked_ids
    document.reload.contracts.pluck(:id).sort
  end

  it 'is routed in Polish' do
    expect(archive_document_contract_link_path(document, own))
      .to eq("/archiwum/dokumenty/#{document.id}/rozliczenia/#{own.id}")
  end

  describe 'PUT (link a contract)' do
    context 'when signed in as the office king, who may read every contract' do
      before { sign_in(king) }

      it 'links the contract and goes back to the document screen' do
        put archive_document_contract_link_path(document, foreign)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(linked_ids).to eq([foreign.id])
        expect(follow_message).to include("Powiązano z rozliczeniem #{foreign.number}")
      end

      it 'adds to the links that are already there' do
        create(:archive_document_contract, document: document, contract: own)

        put archive_document_contract_link_path(document, foreign)

        expect(linked_ids).to eq([own.id, foreign.id].sort)
      end

      it 'is harmless when the contract is already linked' do
        2.times { put archive_document_contract_link_path(document, foreign) }

        expect(linked_ids).to eq([foreign.id])
        expect(response).to have_http_status(:see_other)
      end

      it 'says so for a contract that does not exist' do
        put archive_document_contract_link_path(document, id: 0)

        expect(follow_message).to include(no_access)
      end

      it 'refuses a document in the trash with a message' do
        document.update!(deleted_at: Time.current)

        put archive_document_contract_link_path(document, foreign)

        expect(linked_ids).to be_empty
        expect(follow_message).to include('Dokument jest w koszu')
      end
    end

    context 'when signed in as the office, who may read only the contracts it created' do
      before { sign_in(office) }

      it 'links its own contract' do
        put archive_document_contract_link_path(document, own)

        expect(linked_ids).to eq([own.id])
      end

      it 'cannot link a contract it may not read, and gets the same message as for a missing one' do
        put archive_document_contract_link_path(document, foreign)

        expect(linked_ids).to be_empty
        expect(follow_message).to include(no_access)
      end

      it 'keeps the links to contracts it cannot read when it adds its own' do
        create(:archive_document_contract, document: document, contract: foreign)

        put archive_document_contract_link_path(document, own)

        expect(linked_ids).to eq([own.id, foreign.id].sort)
      end

      it 'refuses a document in the trash' do
        document.update!(deleted_at: Time.current)

        put archive_document_contract_link_path(document, own)

        expect(response).to have_http_status(:found)
        expect(linked_ids).to be_empty
      end
    end

    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first} (they may not edit the archive)" do
        sign_in(create(:user, :with_membership, roles: roles))

        put archive_document_contract_link_path(document, foreign)

        expect(response).to have_http_status(:found)
        expect(linked_ids).to be_empty
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      put archive_document_contract_link_path(document, foreign)

      expect(response.location).to include('/users/sign_in')
      expect(linked_ids).to be_empty
    end
  end

  describe 'DELETE (unlink a contract)' do
    before do
      create(:archive_document_contract, document: document, contract: own)
      create(:archive_document_contract, document: document, contract: foreign)
    end

    context 'when signed in as the office king' do
      before { sign_in(king) }

      it 'unlinks the contract and keeps the others' do
        delete archive_document_contract_link_path(document, own)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(linked_ids).to eq([foreign.id])
        expect(follow_message).to include("Odpięto rozliczenie #{own.number}")
      end

      it 'does not change the settlement contract itself' do
        expect { delete archive_document_contract_link_path(document, own) }
          .not_to(change { own.reload.attributes })
      end

      it 'says so for a contract that is not linked' do
        other = create(:settlement_contract)

        delete archive_document_contract_link_path(document, other)

        expect(follow_message).to include(no_access)
        expect(linked_ids).to eq([own.id, foreign.id].sort)
      end

      it 'refuses a document in the trash with a message' do
        document.update!(deleted_at: Time.current)

        delete archive_document_contract_link_path(document, own)

        expect(linked_ids).to eq([own.id, foreign.id].sort)
        expect(follow_message).to include('Dokument jest w koszu')
      end
    end

    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'unlinks its own contract' do
        delete archive_document_contract_link_path(document, own)

        expect(linked_ids).to eq([foreign.id])
      end

      it 'cannot unlink a contract it may not read' do
        delete archive_document_contract_link_path(document, foreign)

        expect(linked_ids).to eq([own.id, foreign.id].sort)
        expect(follow_message).to include(no_access)
      end
    end

    it 'does nothing for a person without access to the archive' do
      sign_in(create(:user, :with_membership, roles: %w[financial_management]))

      delete archive_document_contract_link_path(document, own)

      expect(response).to have_http_status(:found)
      expect(linked_ids).to eq([own.id, foreign.id].sort)
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      delete archive_document_contract_link_path(document, own)

      expect(response.location).to include('/users/sign_in')
      expect(linked_ids).to eq([own.id, foreign.id].sort)
    end
  end
end
