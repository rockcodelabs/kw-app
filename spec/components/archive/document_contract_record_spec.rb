# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::DocumentContractRecord, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:document).class_name('Archive::DocumentRecord') }
    it { is_expected.to belong_to(:contract).class_name('Settlement::ContractRecord') }
  end

  describe 'validations' do
    it 'links a document to a settlement contract once' do
      link = create(:archive_document_contract)
      duplicate = build(:archive_document_contract, document: link.document, contract: link.contract)

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:contract_id]).to be_present
    end

    it 'allows the same contract on another document (umowa and aneks)' do
      link = create(:archive_document_contract)

      expect(build(:archive_document_contract, contract: link.contract)).to be_valid
    end

    it 'allows one document on several contracts' do
      link = create(:archive_document_contract)

      expect(build(:archive_document_contract, document: link.document)).to be_valid
    end
  end

  describe 'database' do
    it 'removes the link when the settlement contract is deleted' do
      link = create(:archive_document_contract)

      expect { link.contract.delete }.to change(described_class, :count).by(-1)
      expect(Archive::DocumentRecord.exists?(link.document_id)).to be(true)
    end
  end
end
