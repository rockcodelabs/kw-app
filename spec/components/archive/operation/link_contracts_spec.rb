# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::LinkContracts do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }
  let!(:contracts) { create_list(:settlement_contract, 3) }

  def linked_ids
    document.reload.contracts.pluck(:id).sort
  end

  it 'links the given settlement contracts' do
    result = operation.call(document: document, contract_ids: [contracts[0].id, contracts[1].id])

    expect(result).to be_success
    expect(result.value!).to contain_exactly(contracts[0], contracts[1])
    expect(linked_ids).to eq([contracts[0].id, contracts[1].id].sort)
  end

  it 'replaces the set: adds the new ones and unlinks the missing ones' do
    operation.call(document: document, contract_ids: [contracts[0].id, contracts[1].id])

    operation.call(document: document, contract_ids: [contracts[1].id, contracts[2].id])

    expect(linked_ids).to eq([contracts[1].id, contracts[2].id].sort)
  end

  it 'keeps the links that stay (they are not recreated)' do
    operation.call(document: document, contract_ids: [contracts[0].id])
    link_id = document.document_contracts.first.id

    operation.call(document: document, contract_ids: [contracts[0].id, contracts[1].id])

    expect(document.document_contracts.find_by(contract_id: contracts[0].id).id).to eq(link_id)
  end

  it 'is idempotent' do
    2.times { operation.call(document: document, contract_ids: [contracts[0].id]) }

    expect(linked_ids).to eq([contracts[0].id])
    expect(Archive::DocumentContractRecord.count).to eq(1)
  end

  it 'accepts string ids, blank entries and duplicates' do
    operation.call(document: document, contract_ids: [contracts[0].id.to_s, '', nil, contracts[0].id])

    expect(linked_ids).to eq([contracts[0].id])
  end

  it 'unlinks everything when given an empty list' do
    operation.call(document: document, contract_ids: [contracts[0].id])

    expect(operation.call(document: document, contract_ids: [])).to be_success
    expect(linked_ids).to be_empty
  end

  it 'refuses a missing list, so a forgotten parameter cannot unlink everything' do
    operation.call(document: document, contract_ids: [contracts[0].id])

    expect(operation.call(document: document, contract_ids: nil)).to eq(Dry::Monads::Failure(:invalid_ids))
    expect(linked_ids).to eq([contracts[0].id])
  end

  it 'refuses ids that are not numbers' do
    expect(operation.call(document: document, contract_ids: ['abc'])).to eq(Dry::Monads::Failure(:invalid_ids))
  end

  it 'fails for a contract that does not exist and changes nothing' do
    operation.call(document: document, contract_ids: [contracts[0].id])

    result = operation.call(document: document, contract_ids: [contracts[1].id, 0])

    expect(result).to eq(Dry::Monads::Failure([:unknown_contracts, [0]]))
    expect(linked_ids).to eq([contracts[0].id])
  end

  it 'never changes the settlement contracts themselves' do
    expect { operation.call(document: document, contract_ids: [contracts[0].id]) }
      .not_to(change { contracts[0].reload.attributes })
  end

  it 'lets one contract carry several documents (umowa and aneks)' do
    other = create(:archive_document)

    operation.call(document: document, contract_ids: [contracts[0].id])
    operation.call(document: other, contract_ids: [contracts[0].id])

    expect(contracts[0].reload.archive_documents).to contain_exactly(document, other)
  end

  it 'refuses a trashed document' do
    document.update!(deleted_at: Time.current)

    expect(operation.call(document: document, contract_ids: [contracts[0].id])).to eq(Dry::Monads::Failure(:trashed))
    expect(linked_ids).to be_empty
  end
end
