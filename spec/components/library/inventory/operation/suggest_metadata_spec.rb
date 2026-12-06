# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::SuggestMetadata do
  subject(:operation) { described_class.new(client: client) }

  let(:client) { instance_double(Library::Inventory::VisionClient) }
  let(:item) { create(:library_item) }
  let(:scan) { create(:library_scan, :cover, item: item) }
  let!(:tag) { create(:library_tag) }
  let(:metadata) do
    { title: 'Tatry', original_title: nil, publisher: nil, edition_info: nil, doc_type: 'guide',
      region: nil, description: nil, notes: nil, year: nil, authors: [], disciplines: [],
      countries: ['Polska'], tag_ids: [tag.id] }
  end

  it 'sends only the selected scans and returns a suggestion without changing the item' do
    create(:library_scan, item: item)
    expect(client).to receive(:call) do |images:, tags:, regions:, item_text:|
      expect(images.size).to eq(1)
      expect(images.first).to include(kind: 'cover', content_type: 'image/jpeg')
      expect(images.first.fetch(:data)).to start_with("\xFF\xD8".b)
      expect(tags).to include(id: tag.id, name: tag.name)
      expect(item_text).to be_nil
      Dry::Monads::Success(metadata)
    end
    tag

    expect { expect(operation.call(item: item, scan_ids: [scan.id.to_s])).to be_success }
      .not_to change { item.reload.attributes }
  end

  describe 'shelves (regions)' do
    before do
      create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska])
      create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania])
    end

    it 'gives the client the shelves in shelf order with their countries' do
      expect(client).to receive(:call) do |regions:, **|
        expect(regions).to eq([{ name: 'Polska', countries: %w[Polska] }, { name: 'Bałkany', countries: %w[Serbia Albania] }])
        Dry::Monads::Success(metadata)
      end

      expect(operation.call(item: item, scan_ids: [scan.id])).to be_success
    end

    it 'returns the region name chosen from the list' do
      allow(client).to receive(:call).and_return(Dry::Monads::Success(metadata.merge(region: 'Bałkany')))

      expect(operation.call(item: item, scan_ids: [scan.id]).value![:region]).to eq('Bałkany')
    end

    it 'rejects a region that is not a shelf' do
      allow(client).to receive(:call).and_return(Dry::Monads::Success(metadata.merge(region: 'Alpy')))

      result = operation.call(item: item, scan_ids: [scan.id])

      expect(result.failure.first).to eq(:invalid_suggestion)
      expect(result.failure.last).to have_key(:region)
    end
  end

  describe 'from the title only' do
    let(:item) do
      create(:library_item, :guide, title: 'Przewodnik po Serbii', original_title: 'Vodic', publisher: 'Explo',
                                    edition_info: 'Kraków 2019', countries: %w[Serbia])
    end

    it 'needs no scans, sends no image, and passes the known item data' do
      expect(client).to receive(:call) do |images:, item_text:, **|
        expect(images).to eq([])
        expect(item_text).to eq(title: 'Przewodnik po Serbii', original_title: 'Vodic', publisher: 'Explo',
                                edition_info: 'Kraków 2019', doc_type: 'guide', countries: %w[Serbia])
        Dry::Monads::Success(metadata)
      end

      expect(operation.call(item: item, scan_ids: nil, from_title: true)).to be_success
    end

    it 'ignores scan ids that are sent along' do
      other_scan = create(:library_scan)
      allow(client).to receive(:call).and_return(Dry::Monads::Success(metadata))

      expect(operation.call(item: item, scan_ids: [other_scan.id], from_title: true)).to be_success
    end

    it 'does not change the item' do
      allow(client).to receive(:call).and_return(Dry::Monads::Success(metadata.merge(region: nil)))

      expect { operation.call(item: item, scan_ids: nil, from_title: true) }.not_to change { item.reload.attributes }
    end

    it 'refuses an item without a title and does not call OpenAI' do
      item.update_columns(title: ' ')
      expect(client).not_to receive(:call)

      expect(operation.call(item: item, scan_ids: nil, from_title: true).failure).to eq(:missing_title)
    end

    it 'still requires scans when it is not the title path' do
      expect(client).not_to receive(:call)

      expect(operation.call(item: item, scan_ids: nil).failure).to eq(:invalid_scans)
    end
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
