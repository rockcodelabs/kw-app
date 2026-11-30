# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::SuggestMetadata do
  subject(:operation) { described_class.new(client: client) }

  let(:client) { instance_double(Library::Inventory::VisionClient) }
  let(:item) { create(:library_item) }
  let(:scan) { create(:library_scan, :cover, item: item) }
  let(:tag) { create(:library_tag) }
  let(:metadata) do
    { title: 'Tatry', original_title: nil, publisher: nil, edition_info: nil, doc_type: 'guide',
      region: nil, description: nil, notes: nil, year: nil, authors: [], disciplines: [],
      countries: ['Polska'], tag_ids: [tag.id] }
  end

  it 'sends only the selected scans and returns a suggestion without changing the item' do
    create(:library_scan, item: item)
    expect(client).to receive(:call) do |images:, tags:|
      expect(images.size).to eq(1)
      expect(images.first).to include(kind: 'cover', content_type: 'image/jpeg')
      expect(images.first.fetch(:data)).to start_with("\xFF\xD8".b)
      expect(tags).to include(id: tag.id, name: tag.name)
      Dry::Monads::Success(metadata)
    end
    tag

    expect { expect(operation.call(item: item, scan_ids: [scan.id.to_s])).to be_success }
      .not_to change { item.reload.attributes }
  end

  it 'rejects scans from another item without calling OpenAI' do
    expect(client).not_to receive(:call)
    other_scan = create(:library_scan)

    expect(operation.call(item: item, scan_ids: [other_scan.id]).failure).to eq(:invalid_scans)
  end

  it 'returns a validation failure for unknown tags' do
    allow(client).to receive(:call).and_return(Dry::Monads::Success(metadata.merge(tag_ids: [tag.id + 1])))

    expect(operation.call(item: item, scan_ids: [scan.id]).failure.first).to eq(:invalid_suggestion)
  end

  it 'preserves provider failures for the manual fallback' do
    allow(client).to receive(:call).and_return(Dry::Monads::Failure(:timeout))

    expect(operation.call(item: item, scan_ids: [scan.id]).failure).to eq(:timeout)
  end
end
