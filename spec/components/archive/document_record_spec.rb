# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::DocumentRecord, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:contractor).class_name('Settlement::ContractorRecord').optional }
    it { is_expected.to belong_to(:member).class_name('Db::User').optional }
    it { is_expected.to belong_to(:created_by).class_name('Db::User').optional }
    it { is_expected.to have_many(:pages).class_name('Archive::PageRecord').dependent(:destroy) }
    it { is_expected.to have_many(:document_contracts).class_name('Archive::DocumentContractRecord').dependent(:destroy) }
    it { is_expected.to have_many(:contracts).through(:document_contracts) }
  end

  describe 'kind' do
    it 'defines agreement and letter' do
      expect(described_class.kinds).to eq('agreement' => 0, 'letter' => 1)
    end

    it 'is not set after a quick capture' do
      expect(described_class.new.kind).to be_nil
    end

    it 'has a Polish label for every kind' do
      expect(described_class::KIND_LABELS).to eq('agreement' => 'Umowa', 'letter' => 'Pismo')
      expect(described_class.kinds.keys).to match_array(described_class::KIND_LABELS.keys)
    end

    it 'gives the label of the kind, or says it is not set' do
      expect(build(:archive_document, :agreement).kind_label).to eq('Umowa')
      expect(build(:archive_document, :letter).kind_label).to eq('Pismo')
      expect(build(:archive_document).kind_label).to eq('Rodzaj nie ustawiony')
    end
  end

  describe 'validations' do
    it 'is valid with nothing filled in (quick capture)' do
      expect(described_class.new).to be_valid
    end

    it 'is valid with a contractor' do
      expect(build(:archive_document, :with_contractor)).to be_valid
    end

    it 'is valid with a member' do
      expect(build(:archive_document, :with_member)).to be_valid
    end

    it 'rejects a contractor and a member together' do
      document = build(:archive_document, :with_contractor, :with_member)

      expect(document).not_to be_valid
      expect(document.errors[:base].first).to include('kontrahentem albo z członkiem')
    end

    it 'is also protected by a database check constraint' do
      document = create(:archive_document, :with_contractor)

      expect { document.update_columns(user_id: create(:user).id) }.to raise_error(ActiveRecord::StatementInvalid)
    end
  end

  describe 'scopes' do
    let!(:active) { create(:archive_document) }
    let!(:trashed) { create(:archive_document, :trashed) }
    let!(:with_contractor) { create(:archive_document, :with_contractor) }
    let!(:with_member) { create(:archive_document, :with_member) }

    it '.active excludes trashed documents' do
      expect(described_class.active).to contain_exactly(active, with_contractor, with_member)
    end

    it '.trashed returns only trashed documents' do
      expect(described_class.trashed).to contain_exactly(trashed)
    end

    it '.unlinked returns documents with neither contractor nor member' do
      expect(described_class.unlinked).to contain_exactly(active, trashed)
    end

    it '.unlinked combines with .active' do
      expect(described_class.active.unlinked).to contain_exactly(active)
    end
  end

  describe '#trashed?' do
    it 'is false until deleted_at is set' do
      expect(build(:archive_document)).not_to be_trashed
      expect(build(:archive_document, :trashed)).to be_trashed
    end
  end

  describe '#counterparty' do
    it 'is the contractor, the member, or nil' do
      with_contractor = build(:archive_document, :with_contractor)
      with_member = build(:archive_document, :with_member)

      expect(with_contractor.counterparty).to eq(with_contractor.contractor)
      expect(with_member.counterparty).to eq(with_member.member)
      expect(build(:archive_document).counterparty).to be_nil
    end
  end

  describe 'pages' do
    it 'are ordered by position' do
      document = create(:archive_document)
      second = create(:archive_page, document: document, position: 2)
      first = create(:archive_page, document: document, position: 1)

      expect(document.pages).to eq([first, second])
    end

    it 'are destroyed with the document' do
      document = create(:archive_document)
      create_list(:archive_page, 2, document: document)

      expect { document.destroy }.to change(Archive::PageRecord, :count).by(-2)
    end
  end

  describe 'links to settlement contracts' do
    it 'are destroyed with the document but leave the contract alone' do
      link = create(:archive_document_contract)

      expect { link.document.destroy }.to change(Archive::DocumentContractRecord, :count).by(-1)
      expect(Settlement::ContractRecord.exists?(link.contract_id)).to be(true)
    end

    it 'are reachable from the settlement contract' do
      link = create(:archive_document_contract)

      expect(link.contract.archive_documents).to eq([link.document])
    end
  end

  describe 'when the contractor or member is deleted' do
    it 'keeps the document and clears the contractor link' do
      document = create(:archive_document, :with_contractor)

      document.contractor.destroy

      expect(document.reload.contractor_id).to be_nil
    end

    it 'keeps the document and clears the member link' do
      document = create(:archive_document, :with_member)

      document.member.destroy

      expect(document.reload.user_id).to be_nil
    end
  end

  describe 'reverse associations' do
    it 'lists documents on the contractor' do
      document = create(:archive_document, :with_contractor)

      expect(document.contractor.archive_documents).to eq([document])
    end

    it 'lists documents on the member' do
      document = create(:archive_document, :with_member)

      expect(document.member.archive_documents).to eq([document])
    end
  end

  describe 'history' do
    it 'records who changed what' do
      document = create(:archive_document, title: 'Przed')
      editor = create(:user)

      PaperTrail.request(whodunnit: editor.id.to_s, enabled: true) { document.update!(title: 'Po') }

      version = document.versions.last
      expect(version.whodunnit).to eq(editor.id.to_s)
      expect(version.changeset['title']).to eq(%w[Przed Po])
    end
  end
end
