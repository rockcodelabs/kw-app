# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::DocumentContract do
  subject(:contract) { described_class.new }

  def call(input)
    contract.call(input)
  end

  it 'accepts nothing at all (quick capture)' do
    expect(call({})).to be_success
  end

  it 'accepts a fully filled in document and coerces the form strings' do
    contractor = create(:settlement_contractor)

    result = call(kind: 'agreement', title: 'Umowa o dzieło', author: 'Anna Nowak', counterparty_name: 'ACME',
                  internal_number: 'KW/12/2026', external_number: 'UM/12/2026', document_date: '2026-03-12',
                  contractor_id: contractor.id.to_s, user_id: '')

    expect(result).to be_success
    expect(result.to_h).to eq(kind: 'agreement', title: 'Umowa o dzieło', author: 'Anna Nowak',
                              counterparty_name: 'ACME', internal_number: 'KW/12/2026',
                              external_number: 'UM/12/2026', document_date: Date.new(2026, 3, 12),
                              contractor_id: contractor.id, user_id: nil)
  end

  it 'turns blank form fields into nil' do
    result = call(kind: '', title: '', document_date: '', contractor_id: '')

    expect(result).to be_success
    expect(result.to_h).to eq(kind: nil, title: nil, document_date: nil, contractor_id: nil)
  end

  it 'drops fields it does not know, so they cannot be mass-assigned' do
    result = call(title: 'X', id: 5, created_by_id: 7, deleted_at: '2026-01-01', ocr_text: 'x')

    expect(result.to_h).to eq(title: 'X')
  end

  describe 'kind' do
    it 'accepts agreement and letter' do
      expect(call(kind: 'agreement')).to be_success
      expect(call(kind: 'letter')).to be_success
    end

    it 'rejects an unknown kind' do
      expect(call(kind: 'invoice').errors.to_h).to eq(kind: ['nieznany rodzaj dokumentu'])
    end
  end

  describe 'texts' do
    it 'rejects too long texts and numbers' do
      errors = call(title: 'a' * 256, internal_number: 'b' * 101).errors.to_h

      expect(errors[:title].first).to include('255')
      expect(errors[:internal_number].first).to include('100')
    end

    it 'accepts texts at the limit' do
      expect(call(title: 'a' * 255, external_number: 'b' * 100)).to be_success
    end
  end

  describe 'document_date' do
    it 'rejects text that is not a date' do
      expect(call(document_date: 'jutro').errors.to_h).to eq(document_date: ['musi być poprawną datą'])
    end

    it 'rejects an impossible date' do
      expect(call(document_date: '2026-02-31')).to be_failure
    end

    it 'rejects dates before 1900 and more than a year ahead' do
      expect(call(document_date: '1899-12-31').errors.to_h).to have_key(:document_date)
      expect(call(document_date: (Date.current + 2.years).to_s).errors.to_h).to have_key(:document_date)
    end

    it 'accepts today and a date up to a year ahead' do
      expect(call(document_date: Date.current.to_s)).to be_success
      expect(call(document_date: (Date.current + 11.months).to_s)).to be_success
    end
  end

  describe 'counterparty' do
    it 'accepts an existing contractor or member' do
      expect(call(contractor_id: create(:settlement_contractor).id)).to be_success
      expect(call(user_id: create(:user).id)).to be_success
    end

    it 'rejects a contractor or member that does not exist' do
      expect(call(contractor_id: 0).errors.to_h).to eq(contractor_id: ['nie ma takiego kontrahenta'])
      expect(call(user_id: 0).errors.to_h).to eq(user_id: ['nie ma takiego członka'])
    end

    it 'rejects a contractor and a member together' do
      result = call(contractor_id: create(:settlement_contractor).id, user_id: create(:user).id)

      message = 'dokument może być powiązany z kontrahentem albo z członkiem, nie z obojgiem'
      expect(result.errors.to_h[nil]).to eq([message])
    end

    it 'rejects an id that is not a number' do
      expect(call(contractor_id: 'abc').errors.to_h).to eq(contractor_id: ['musi być liczbą całkowitą'])
    end
  end
end
