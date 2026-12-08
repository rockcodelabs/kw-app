# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::Restore do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document, :trashed) }

  it 'brings the document back' do
    result = operation.call(document: document)

    expect(result).to be_success
    expect(result.value!).to eq(document)
    expect(document.reload).not_to be_trashed
    expect(Archive::DocumentRecord.active).to include(document)
  end

  it 'does nothing when the document is not in the trash' do
    active = create(:archive_document)

    expect(operation.call(document: active)).to be_success
    expect(active.reload).not_to be_trashed
  end

  it 'brings back the pages, the links and the counterparty untouched' do
    document = create(:archive_document, :with_contractor)
    page = create(:archive_page, document: document).reload
    contract = create(:settlement_contract)
    create(:archive_document_contract, document: document, contract: contract)
    Archive::Operation::Trash.new.call(document: document)

    operation.call(document: document)

    expect(document.reload.pages).to eq([page])
    expect(document.contracts).to eq([contract])
    expect(File).to exist(page.file.path)
  end
end
