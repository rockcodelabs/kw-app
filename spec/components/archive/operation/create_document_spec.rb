# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::CreateDocument do
  subject(:operation) { described_class.new }

  let(:user) { create(:user, roles: ['office']) }

  describe 'creating a document from photos (quick capture)' do
    it 'saves the document with its pages and no other data' do
      result = operation.call(user: user, files: [image_upload, image_upload])

      expect(result).to be_success
      document = result.value!
      expect(document).to be_persisted
      expect(document.created_by).to eq(user)
      expect(document.title).to be_nil
      expect(document.kind).to be_nil
      expect(document.pages.map(&:position)).to eq([1, 2])
      expect(stored_page_files.size).to eq(4) # two JPEGs and their thumbnails
    end

    it 'stores each page as a private, converted file' do
      document = operation.call(user: user, files: [image_upload]).value!

      expect(document.pages.first.file.path).to include("/archive/pages/#{document.pages.first.id}/")
      expect(document.pages.first.content_type).to eq('image/jpeg')
    end

    it 'ignores empty file fields that browsers send' do
      result = operation.call(user: user, files: ['', nil, image_upload])

      expect(result.value!.pages.size).to eq(1)
    end
  end

  describe 'with attributes' do
    it 'fills in the document' do
      contractor = create(:settlement_contractor)

      document = operation.call(
        user: user, files: [image_upload],
        attributes: { kind: 'agreement', title: ' Umowa o dzieło ', document_date: '2026-03-12',
                      contractor_id: contractor.id.to_s, internal_number: '' }
      ).value!

      expect(document).to have_attributes(kind: 'agreement', title: 'Umowa o dzieło', contractor: contractor,
                                          document_date: Date.new(2026, 3, 12), internal_number: nil)
    end

    it 'cannot set the creator, the trash flag or an id' do
      other = create(:user)

      document = operation.call(
        user: user, files: [image_upload],
        attributes: { title: 'X', created_by_id: other.id, deleted_at: '2026-01-01', id: 999_999 }
      ).value!

      expect(document.created_by).to eq(user)
      expect(document.deleted_at).to be_nil
      expect(document.id).not_to eq(999_999)
    end

    it 'works with ActionController::Parameters' do
      params = ActionController::Parameters.new(title: 'Pismo', kind: 'letter').permit(:title, :kind)

      expect(operation.call(user: user, files: [image_upload], attributes: params).value!)
        .to have_attributes(title: 'Pismo', kind: 'letter')
    end

    it 'fails with the field errors and creates nothing' do
      result = operation.call(user: user, files: [image_upload], attributes: { kind: 'invoice', title: 'a' * 300 })

      expect(result).to be_failure
      type, errors = result.failure
      expect(type).to eq(:invalid)
      expect(errors.keys).to contain_exactly(:kind, :title)
      expect(Archive::DocumentRecord.count).to eq(0)
      expect(stored_page_files).to be_empty
    end
  end

  describe 'failures' do
    it 'needs at least one photo' do
      expect(operation.call(user: user, files: [])).to eq(Dry::Monads::Failure(:no_files))
      expect(operation.call(user: user, files: nil)).to eq(Dry::Monads::Failure(:no_files))
      expect(operation.call(user: user, files: ['', nil])).to eq(Dry::Monads::Failure(:no_files))
      expect(Archive::DocumentRecord.count).to eq(0)
    end

    it 'takes at most 20 pages and creates nothing when there are more' do
      result = operation.call(user: user, files: Array.new(21) { image_upload })

      expect(result).to eq(Dry::Monads::Failure([:too_many_pages, 20]))
      expect(Archive::DocumentRecord.count).to eq(0)
      expect(Archive::PageRecord.count).to eq(0)
    end

    it 'creates nothing when one file is not allowed, and stores none of the good ones' do
      result = operation.call(user: user, files: [image_upload, svg_upload, image_upload])

      expect(result).to be_failure
      type, messages = result.failure
      expect(type).to eq(:invalid_file)
      expect(messages).to be_present
      expect(Archive::DocumentRecord.count).to eq(0)
      expect(Archive::PageRecord.count).to eq(0)
      expect(stored_page_files).to be_empty
    end
  end
end
