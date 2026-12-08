# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::UpdateDocument do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document, title: 'Stary tytuł', author: 'Jan', internal_number: 'KW/1') }

  it 'updates the given fields, strips whitespace and coerces the form values' do
    result = operation.call(document: document, attributes: { title: '  Umowa o dzieło ', kind: 'agreement',
                                                              document_date: '2026-03-12', external_number: 'UM/12' })

    expect(result).to be_success
    expect(document.reload).to have_attributes(title: 'Umowa o dzieło', kind: 'agreement', external_number: 'UM/12',
                                               document_date: Date.new(2026, 3, 12))
  end

  it 'leaves the fields that are not given alone' do
    operation.call(document: document, attributes: { title: 'Nowy' })

    expect(document.reload).to have_attributes(title: 'Nowy', author: 'Jan', internal_number: 'KW/1')
  end

  it 'clears a field that is sent blank' do
    operation.call(document: document, attributes: { author: '   ', internal_number: '' })

    expect(document.reload).to have_attributes(author: nil, internal_number: nil)
  end

  it 'returns the updated document' do
    expect(operation.call(document: document, attributes: { title: 'X' }).value!).to eq(document)
  end

  it 'works with permitted ActionController::Parameters' do
    params = ActionController::Parameters.new(title: 'Z formularza', hack: 1).permit(:title)

    expect(operation.call(document: document, attributes: params)).to be_success
    expect(document.reload.title).to eq('Z formularza')
  end

  it 'cannot change the creator, the trash flag or the id' do
    other = create(:user)

    operation.call(document: document, attributes: { title: 'X', created_by_id: other.id, deleted_at: '2026-01-01',
                                                     id: 12_345 })

    expect(document.reload).to have_attributes(created_by_id: document.created_by_id, deleted_at: nil)
    expect(document.id).not_to eq(12_345)
  end

  describe 'invalid input' do
    it 'fails with the field errors and changes nothing' do
      result = operation.call(document: document,
                              attributes: { title: 'Dobry', kind: 'invoice', document_date: 'jutro' })

      type, errors = result.failure
      expect(type).to eq(:invalid)
      expect(errors.keys).to contain_exactly(:kind, :document_date)
      expect(document.reload.title).to eq('Stary tytuł')
    end
  end

  describe 'counterparty' do
    let(:contractor) { create(:settlement_contractor) }
    let(:member) { create(:user) }

    it 'links a contractor' do
      operation.call(document: document, attributes: { contractor_id: contractor.id.to_s })

      expect(document.reload.contractor).to eq(contractor)
    end

    it 'links a member' do
      operation.call(document: document, attributes: { user_id: member.id })

      expect(document.reload.member).to eq(member)
    end

    it 'switches from a member to a contractor without sending the member field' do
      document.update!(member: member)

      expect(operation.call(document: document, attributes: { contractor_id: contractor.id })).to be_success
      expect(document.reload).to have_attributes(contractor_id: contractor.id, user_id: nil)
    end

    it 'switches from a contractor to a member without sending the contractor field' do
      document.update!(contractor: contractor)

      expect(operation.call(document: document, attributes: { user_id: member.id })).to be_success
      expect(document.reload).to have_attributes(contractor_id: nil, user_id: member.id)
    end

    it 'unlinks the counterparty when the field is sent blank' do
      document.update!(contractor: contractor)

      operation.call(document: document, attributes: { contractor_id: '', user_id: '' })

      expect(document.reload).to have_attributes(contractor_id: nil, user_id: nil)
    end

    it 'does not touch the counterparty when neither field is sent' do
      document.update!(contractor: contractor)

      operation.call(document: document, attributes: { title: 'Inny' })

      expect(document.reload.contractor).to eq(contractor)
    end

    it 'rejects both together and keeps the old link' do
      document.update!(contractor: contractor)

      result = operation.call(document: document, attributes: { contractor_id: contractor.id, user_id: member.id })

      expect(result).to be_failure
      expect(result.failure.first).to eq(:invalid)
      expect(document.reload).to have_attributes(contractor_id: contractor.id, user_id: nil)
    end

    it 'rejects a contractor that does not exist' do
      result = operation.call(document: document, attributes: { contractor_id: 0 })

      expect(result.failure.last).to eq(contractor_id: ['nie ma takiego kontrahenta'])
    end

    it 'keeps the OCR name hint as plain text' do
      operation.call(document: document, attributes: { counterparty_name: 'Urząd Miasta Leszna' })

      expect(document.reload.counterparty_name).to eq('Urząd Miasta Leszna')
    end
  end

  it 'refuses a trashed document' do
    document.update!(deleted_at: Time.current)

    expect(operation.call(document: document, attributes: { title: 'X' })).to eq(Dry::Monads::Failure(:trashed))
    expect(document.reload.title).to eq('Stary tytuł')
  end

  it 'records who changed what in the history' do
    editor = create(:user)

    PaperTrail.request(whodunnit: editor.id.to_s, enabled: true) do
      operation.call(document: document, attributes: { title: 'Po zmianie' })
    end

    version = document.versions.last
    expect(version.whodunnit).to eq(editor.id.to_s)
    expect(version.changeset['title']).to eq(['Stary tytuł', 'Po zmianie'])
  end
end
