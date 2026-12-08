# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::Trash do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document, :with_contractor) }

  it 'moves the document to the trash' do
    result = operation.call(document: document)

    expect(result).to be_success
    expect(result.value!).to eq(document)
    expect(document.reload).to be_trashed
    expect(Archive::DocumentRecord.active).not_to include(document)
    expect(Archive::DocumentRecord.trashed).to include(document)
  end

  it 'keeps the pages, their files, the links and the counterparty' do
    page = create(:archive_page, document: document).reload
    contract = create(:settlement_contract)
    create(:archive_document_contract, document: document, contract: contract)

    operation.call(document: document)

    expect(File).to exist(page.file.path)
    expect(document.reload.pages).to eq([page])
    expect(document.contracts).to eq([contract])
    expect(document.contractor).to be_present
  end

  it 'does nothing when the document is already in the trash (a double click)' do
    first_time = 2.days.ago.change(usec: 0)
    document.update!(deleted_at: first_time)

    expect(operation.call(document: document)).to be_success
    expect(document.reload.deleted_at).to eq(first_time)
  end

  it 'records who did it in the history' do
    user = create(:user)

    PaperTrail.request(whodunnit: user.id.to_s, enabled: true) { operation.call(document: document) }

    version = document.versions.last
    expect(version.event).to eq('update')
    expect(version.whodunnit).to eq(user.id.to_s)
    expect(version.object_changes).to include('deleted_at')
  end
end
