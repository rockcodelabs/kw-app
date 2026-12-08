# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::LinkedDocuments do
  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:office_ability) { Ability.new(office) }
  let(:member_ability) { Ability.new(create(:user, :with_membership)) }

  describe '.for_contract' do
    let(:contract) { create(:settlement_contract) }
    let!(:older) { create(:archive_document, title: 'Starsza', document_date: Date.new(2025, 1, 1)) }
    let!(:newer) { create(:archive_document, title: 'Nowsza', document_date: Date.new(2026, 1, 1)) }
    let!(:trashed) { create(:archive_document, :trashed, title: 'W koszu') }
    let!(:unrelated) { create(:archive_document, title: 'Inna') }

    before do
      [older, newer, trashed].each do |document|
        create(:archive_document_contract, document: document, contract: contract)
      end
    end

    it 'lists the documents linked to the contract, newest first, without the trash' do
      expect(described_class.for_contract(contract, office_ability).to_a).to eq([newer, older])
    end

    it 'does not list the trash, also not for the people who may open it elsewhere' do
      king = Ability.new(create(:user, :with_membership, roles: ['office_king']))

      expect(described_class.for_contract(contract, king).to_a).to eq([newer, older])
    end

    it 'shows nothing to a person who may not see the archive' do
      expect(described_class.for_contract(contract, member_ability)).to be_empty
    end

    it 'does not list a document twice' do
      create(:archive_document_contract, document: newer, contract: create(:settlement_contract))

      expect(described_class.for_contract(contract, office_ability).to_a).to eq([newer, older])
    end
  end

  describe '.for_contractor' do
    let(:contractor) { create(:settlement_contractor) }
    let!(:mine) { create(:archive_document, contractor: contractor, document_date: Date.new(2026, 5, 1)) }
    let!(:earlier) { create(:archive_document, contractor: contractor, document_date: Date.new(2024, 5, 1)) }
    let!(:undated) { create(:archive_document, contractor: contractor) }

    before do
      create(:archive_document, :trashed, contractor: contractor)
      create(:archive_document, contractor: create(:settlement_contractor))
    end

    it 'lists the active documents of the contractor, newest date first, undated last' do
      expect(described_class.for_contractor(contractor, office_ability).to_a).to eq([mine, earlier, undated])
    end

    it 'shows nothing to a person who may not see the archive' do
      expect(described_class.for_contractor(contractor, member_ability)).to be_empty
    end
  end
end
