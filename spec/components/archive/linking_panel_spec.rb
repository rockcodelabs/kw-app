# frozen_string_literal: true

require 'rails_helper'

# What the counterparty and contracts cards of the document screen show, for one person (docs/DOCUMENT_ARCHIVE_PLAN.md
# decision 10 and the answer B: contracts are only offered to people who may already read them).
RSpec.describe Archive::LinkingPanel do
  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:king) { create(:user, :with_membership, roles: ['office_king']) }
  let(:document) { create(:archive_document) }

  def panel(user, document: self.document, find_party: nil, find_contract: nil)
    described_class.new(document: document, ability: Ability.new(user), find_party: find_party,
                        find_contract: find_contract)
  end

  describe '#suggestions' do
    let!(:leszno) { create(:settlement_contractor, name: 'Urząd Miasta Leszno') }
    let!(:jan) { create(:user, first_name: 'Jan', last_name: 'Kowalski') }

    it 'proposes contractors and members matching the name written on the document' do
      document.update!(counterparty_name: 'Urząd Miasta Leszna')

      expect(panel(office).suggestions[:contractors]).to eq([leszno])
      expect(panel(office).suggestions[:members]).to be_empty
    end

    it 'proposes members too' do
      document.update!(counterparty_name: 'Jan Kowalski')

      expect(panel(office).suggestions[:members]).to eq([jan])
    end

    it 'proposes nothing without a name on the document' do
      expect(panel(office).suggestions).to eq(contractors: [], members: [])
    end

    it 'proposes nothing once a counterparty is linked' do
      document.update!(counterparty_name: 'Urząd Miasta Leszna', contractor: leszno)

      expect(panel(office).suggestions).to eq(contractors: [], members: [])
    end

    it 'proposes nothing while the person is searching themselves' do
      document.update!(counterparty_name: 'Urząd Miasta Leszna')

      expect(panel(office, find_party: 'acme').suggestions).to eq(contractors: [], members: [])
    end
  end

  describe '#party_results' do
    let!(:acme) { create(:settlement_contractor, name: 'ACME Sp. z o.o.') }
    let!(:anna) { create(:user, first_name: 'Anna', last_name: 'Nowak') }

    it 'finds contractors and members by what the person typed' do
      expect(panel(office, find_party: 'acme').party_results[:contractors]).to eq([acme])
      expect(panel(office, find_party: 'Nowak Anna').party_results[:members]).to eq([anna])
    end

    it 'finds a contractor by NIP' do
      acme.update!(nip: '675-123-45-67')

      expect(panel(office, find_party: '6751234567').party_results[:contractors]).to eq([acme])
    end

    it 'is empty without a search' do
      expect(panel(office).party_results).to eq(contractors: [], members: [])
      expect(panel(office, find_party: '  ').party_results).to eq(contractors: [], members: [])
    end
  end

  describe 'contracts' do
    let!(:own) { create(:settlement_contract, creator: office, title: 'Moje rozliczenie') }
    let!(:foreign) { create(:settlement_contract, title: 'Cudze rozliczenie') }

    describe '#linked_contracts and #hidden_contracts_count' do
      before do
        create(:archive_document_contract, document: document, contract: own)
        create(:archive_document_contract, document: document, contract: foreign)
      end

      it 'shows the office only the contracts it may read and counts the others' do
        panel = panel(office)

        expect(panel.linked_contracts).to eq([own])
        expect(panel.hidden_contracts_count).to eq(1)
      end

      it 'shows the office king every contract' do
        panel = panel(king)

        expect(panel.linked_contracts).to contain_exactly(own, foreign)
        expect(panel.hidden_contracts_count).to eq(0)
      end

      it 'shows the contract numbers in order' do
        expect(panel(king).linked_contracts.map(&:id)).to eq([own.id, foreign.id].sort)
      end
    end

    describe '#contracts_pickable?' do
      it 'is true for a person who may read some contract' do
        expect(panel(king)).to be_contracts_pickable
        expect(panel(office)).to be_contracts_pickable # the office created one
      end

      it 'is false for a person who may read no contract at all' do
        stranger = create(:user, :with_membership, roles: ['office'])

        expect(panel(stranger)).not_to be_contracts_pickable
      end
    end

    describe '#contract_results' do
      it 'finds only contracts the person may read' do
        expect(panel(office, find_contract: 'rozliczenie').contract_results).to eq([own])
        expect(panel(king, find_contract: 'rozliczenie').contract_results).to contain_exactly(own, foreign)
      end

      it 'leaves out the contracts that are already linked' do
        create(:archive_document_contract, document: document, contract: own)

        expect(panel(king, find_contract: 'rozliczenie').contract_results).to eq([foreign])
      end

      it 'is empty without a search' do
        expect(panel(king).contract_results).to be_empty
        expect(panel(king, find_contract: '').contract_results).to be_empty
      end
    end
  end
end
