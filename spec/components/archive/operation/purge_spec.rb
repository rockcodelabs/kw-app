# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::Purge do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document, :trashed, :with_contractor) }

  it 'deletes the document for good with its pages, files and links' do
    page = create(:archive_page, document: document).reload
    path = page.file.path
    thumb = page.file.thumb.path
    create(:archive_document_contract, document: document)

    result = operation.call(document: document)

    expect(result).to be_success
    expect(Archive::DocumentRecord.exists?(document.id)).to be(false)
    expect(Archive::PageRecord.exists?(page.id)).to be(false)
    expect(Archive::DocumentContractRecord.where(document_id: document.id)).to be_empty
    expect(File).not_to exist(path)
    expect(File).not_to exist(thumb)
  end

  it 'leaves the settlement contract and the contractor alone' do
    link = create(:archive_document_contract, document: document)

    operation.call(document: document)

    expect(Settlement::ContractRecord.exists?(link.contract_id)).to be(true)
    expect(Settlement::ContractorRecord.exists?(document.contractor_id)).to be(true)
  end

  it 'does not touch the files of other documents' do
    other_page = create(:archive_page).reload
    create(:archive_page, document: document)

    operation.call(document: document)

    expect(File).to exist(other_page.file.path)
  end

  it 'refuses a document that is not in the trash, so deleting for good takes two steps' do
    active = create(:archive_document)
    page = create(:archive_page, document: active).reload

    expect(operation.call(document: active)).to eq(Dry::Monads::Failure(:not_trashed))
    expect(Archive::DocumentRecord.exists?(active.id)).to be(true)
    expect(File).to exist(page.file.path)
  end

  it 'keeps a record of the deletion in the history' do
    user = create(:user)

    PaperTrail.request(whodunnit: user.id.to_s, enabled: true) { operation.call(document: document) }

    version = PaperTrail::Version.where(item_type: 'Archive::DocumentRecord', item_id: document.id).last
    expect(version.event).to eq('destroy')
    expect(version.whodunnit).to eq(user.id.to_s)
  end
end
