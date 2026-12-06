# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::CreateItem do
  subject(:operation) { described_class.new }

  let(:inventory) { create(:library_inventory) }
  let(:attributes) { { title: 'Nowa książka', doc_type: :book, publisher: 'Explo' } }

  describe '#call' do
    it 'assigns the next physical number and records a check' do
      create(:library_item, item_id: 44)

      result = operation.call(inventory: inventory, attributes: attributes)

      expect(result).to be_success
      expect(result.success).to have_attributes(item_id: 45, title: 'Nowa książka', publisher: 'Explo')
      expect(inventory.checked_items).to contain_exactly(result.success)
    end

    it 'puts a new guide on the chosen shelf' do
      region = create(:library_region)

      result = operation.call(inventory: inventory, attributes: attributes.merge(doc_type: :guide, region_id: region.id))

      expect(result).to be_success
      expect(result.success.reload.shelf).to eq(region)
    end

    it 'creates a guide without a shelf when the shelf is blank' do
      result = operation.call(inventory: inventory, attributes: attributes.merge(doc_type: :guide, region_id: ''))

      expect(result).to be_success
      expect(result.success.shelf).to be_nil
    end

    it 'refuses a shelf for a book and creates nothing' do
      region = create(:library_region)

      result = operation.call(inventory: inventory, attributes: attributes.merge(doc_type: :book, region_id: region.id))

      expect(result).to be_failure
      expect(result.failure.first).to eq(:invalid)
      expect(result.failure.last.errors[:base]).to eq(['Półkę ma tylko przewodnik'])
      expect(Library::ItemRecord.count).to eq(0)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'refuses an unknown shelf and creates nothing' do
      result = operation.call(inventory: inventory, attributes: attributes.merge(doc_type: :guide, region_id: 999_999))

      expect(result).to be_failure
      expect(result.failure.last.errors[:base]).to eq(['Wybierz półkę z listy'])
      expect(Library::ItemRecord.count).to eq(0)
    end

    it 'does not allow the caller to choose the physical number' do
      create(:library_item, item_id: 44)

      result = operation.call(inventory: inventory, attributes: attributes.merge(item_id: 999))

      expect(result.success.item_id).to eq(45)
    end

    it 'locks the items table while assigning the number' do
      connection = Library::ItemRecord.connection
      allow(connection).to receive(:execute).and_call_original
      expect(connection).to receive(:execute)
        .with('LOCK TABLE library_items IN SHARE ROW EXCLUSIVE MODE')
        .and_call_original

      operation.call(inventory: inventory, attributes: attributes)
    end

    it 'returns the invalid item and creates nothing when attributes are invalid' do
      result = operation.call(inventory: inventory, attributes: attributes.merge(title: ''))

      expect(result).to be_failure
      expect(result.failure.first).to eq(:invalid)
      expect(result.failure.last).to be_a(Library::ItemRecord)
      expect(result.failure.last.errors[:title]).to be_present
      expect(Library::ItemRecord.count).to eq(0)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'rolls back the item when recording the check fails' do
      invalid_check = build(:library_inventory_check, inventory: inventory)
      allow(Library::InventoryCheckRecord).to receive(:create!)
        .and_raise(ActiveRecord::RecordInvalid.new(invalid_check))

      result = operation.call(inventory: inventory, attributes: attributes)

      expect(result).to be_failure
      expect(Library::ItemRecord.count).to eq(0)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'fails without writing when the inventory is closed' do
      closed = create(:library_inventory, :closed)

      result = operation.call(inventory: closed, attributes: attributes)

      expect(result).to be_failure
      expect(result.failure).to eq([:inventory_closed, closed])
      expect(Library::ItemRecord.count).to eq(0)
    end

    it 'uses the current inventory by default' do
      inventory

      result = operation.call(attributes: attributes)

      expect(result).to be_success
      expect(inventory.checked_items).to contain_exactly(result.success)
    end

    it 'fails when there is no current inventory' do
      result = operation.call(attributes: attributes)

      expect(result).to be_failure
      expect(result.failure).to eq([:no_inventory])
    end
  end
end
