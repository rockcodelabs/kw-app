# frozen_string_literal: true

require 'rails_helper'

# Linking a document to a contractor or a club member (one of the two), and unlinking it.
RSpec.describe 'Archive::Admin::DocumentCounterparties', type: :request do
  before { allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true }) }

  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: 'Umowa o dzieło') }
  let(:contractor) { create(:settlement_contractor, name: 'ACME Sp. z o.o.') }
  let(:member) { create(:user, first_name: 'Jan', last_name: 'Kowalski') }

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def follow_message
    follow_redirect!
    response.body
  end

  it 'is routed in Polish' do
    expect(archive_document_counterparty_path(document)).to eq("/archiwum/dokumenty/#{document.id}/kontrahent")
  end

  describe 'PATCH (link a contractor or a member)' do
    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'links a contractor and goes back to the document screen' do
        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(document.reload.contractor).to eq(contractor)
        expect(follow_message).to include('Powiązano z kontrahentem: ACME Sp. z o.o.')
      end

      it 'links a member' do
        patch archive_document_counterparty_path(document), params: { user_id: member.id }

        expect(document.reload.member).to eq(member)
        expect(follow_message).to include('Powiązano z członkiem: Jan Kowalski')
      end

      it 'switches from a member to a contractor and back' do
        document.update!(member: member)

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }
        expect(document.reload).to have_attributes(contractor_id: contractor.id, user_id: nil)

        patch archive_document_counterparty_path(document), params: { user_id: member.id }
        expect(document.reload).to have_attributes(contractor_id: nil, user_id: member.id)
      end

      it 'keeps the name written on the document' do
        document.update!(counterparty_name: 'Urząd Miasta Leszna')

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

        expect(document.reload.counterparty_name).to eq('Urząd Miasta Leszna')
      end

      it 'asks to choose when nothing was sent' do
        patch archive_document_counterparty_path(document)

        expect(follow_message).to include('Wybierz kontrahenta lub członka')
        expect(document.reload.counterparty).to be_nil
      end

      it 'refuses a contractor and a member together and keeps the old link' do
        document.update!(contractor: contractor)

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id, user_id: member.id }

        expect(follow_message).to include('Wybierz kontrahenta lub członka')
        expect(document.reload).to have_attributes(contractor_id: contractor.id, user_id: nil)
      end

      it 'says so when the contractor or member does not exist' do
        patch archive_document_counterparty_path(document), params: { contractor_id: 0 }
        expect(follow_message).to include('nie ma takiego kontrahenta')

        patch archive_document_counterparty_path(document), params: { user_id: 0 }
        expect(follow_message).to include('nie ma takiego członka')
        expect(document.reload.counterparty).to be_nil
      end

      it 'ignores any other field' do
        patch archive_document_counterparty_path(document),
              params: { contractor_id: contractor.id, title: 'Zmiana', created_by_id: 999, deleted_at: '2026-01-01' }

        expect(document.reload).to have_attributes(title: 'Umowa o dzieło', deleted_at: nil)
      end

      it 'refuses a document in the trash' do
        document.update!(deleted_at: Time.current)

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

        expect(response).to have_http_status(:found)
        expect(document.reload.contractor_id).to be_nil
      end

      it 'redirects for a document that does not exist' do
        patch archive_document_counterparty_path(document_id: 0), params: { contractor_id: contractor.id }

        expect(response).to have_http_status(:found)
      end
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot be changed" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

        expect(document.reload.contractor_id).to be_nil
        expect(follow_message).to include('Dokument jest w koszu')
      end
    end

    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "does nothing for #{roles.empty? ? 'a plain member' : roles.first}" do
        sign_in_with(roles)

        patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

        expect(response).to have_http_status(:found)
        expect(document.reload.contractor_id).to be_nil
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      patch archive_document_counterparty_path(document), params: { contractor_id: contractor.id }

      expect(response.location).to include('/users/sign_in')
      expect(document.reload.contractor_id).to be_nil
    end
  end

  describe 'DELETE (unlink)' do
    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'unlinks a contractor' do
        document.update!(contractor: contractor)

        delete archive_document_counterparty_path(document)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(archive_document_path(document))
        expect(document.reload.counterparty).to be_nil
        expect(follow_message).to include('Usunięto powiązanie')
      end

      it 'unlinks a member' do
        document.update!(member: member)

        delete archive_document_counterparty_path(document)

        expect(document.reload.counterparty).to be_nil
      end

      it 'keeps the name written on the document, so suggestions come back' do
        document.update!(contractor: contractor, counterparty_name: 'ACME')

        delete archive_document_counterparty_path(document)

        expect(document.reload.counterparty_name).to eq('ACME')
      end

      it 'is harmless when nothing is linked' do
        delete archive_document_counterparty_path(document)

        expect(response).to have_http_status(:see_other)
      end

      it 'refuses a document in the trash' do
        document.update!(contractor: contractor, deleted_at: Time.current)

        delete archive_document_counterparty_path(document)

        expect(document.reload.contractor).to eq(contractor)
      end
    end

    it 'does nothing for a person without access' do
      document.update!(contractor: contractor)
      sign_in_with(%w[marketing])

      delete archive_document_counterparty_path(document)

      expect(response).to have_http_status(:found)
      expect(document.reload.contractor).to eq(contractor)
    end

    it 'sends a visitor who is not signed in to the sign-in page' do
      document.update!(contractor: contractor)

      delete archive_document_counterparty_path(document)

      expect(response.location).to include('/users/sign_in')
      expect(document.reload.contractor).to eq(contractor)
    end
  end
end
