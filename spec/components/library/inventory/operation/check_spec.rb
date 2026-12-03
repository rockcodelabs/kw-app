# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Check do
  subject(:operation) { described_class.new }

  let(:inventory) { create(:library_inventory) }

  describe '#call' do
    it 'does not touch the countries or any other item data' do
      item = create(:library_item, item_id: 123, countries: ['Polska'])
      before = item.attributes

      expect(operation.call(inventory: inventory, number: 123)).to be_success

      expect(item.reload.attributes).to eq(before)
    end

    it 'records an item found by its physical number' do
      item = create(:library_item, item_id: 123)

      result = operation.call(inventory: inventory, number: '123')

      expect(result).to be_success
      expect(result.success).to eq(item)
      expect(inventory.checks.find_by(item: item)).to be_present
    end

    it 'stores a note with the check' do
      item = create(:library_item, item_id: 123)

      operation.call(inventory: inventory, number: 123, note: 'Dolna półka')

      expect(inventory.checks.find_by(item: item).note).to eq('Dolna półka')
    end

    it 'is idempotent when the same item is checked again' do
      item = create(:library_item, item_id: 123)
      operation.call(inventory: inventory, number: 123)

      expect { operation.call(inventory: inventory, number: 123) }
        .not_to change(Library::InventoryCheckRecord, :count)
    end

    it 'returns unknown_number when no item has the number' do
      result = operation.call(inventory: inventory, number: 999)

      expect(result).to be_failure
      expect(result.failure).to eq([:unknown_number, 999])
    end

    it 'returns unknown_number for a non-numeric value' do
      result = operation.call(inventory: inventory, number: 'abc')

      expect(result).to be_failure
      expect(result.failure).to eq([:unknown_number, 'abc'])
    end

    it 'returns ordered candidates when the physical number is ambiguous' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)

      result = operation.call(inventory: inventory, number: 302)

      expect(result).to be_failure
      expect(result.failure).to eq([:ambiguous_number, [first, second]])
      expect(inventory.checks).to be_empty
    end

    it 'records the selected candidate for an ambiguous number' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)

      result = operation.call(inventory: inventory, number: 302, selected_item_id: second.id)

      expect(result).to be_success
      expect(result.success).to eq(second)
      expect(inventory.checked_items).to contain_exactly(second)
      expect(inventory.checked_items).not_to include(first)
    end

    it 'rejects a selection that is not one of the candidates' do
      create(:library_item, item_id: 302)
      create(:library_item, item_id: 302)
      other = create(:library_item, item_id: 303)

      result = operation.call(inventory: inventory, number: 302, selected_item_id: other.id)

      expect(result).to be_failure
      expect(result.failure.first).to eq(:invalid_selection)
      expect(inventory.checks).to be_empty
    end

    it 'allows a lent-out item to be checked when it is physically present' do
      reservation = create(:library_item_reservation)

      result = operation.call(inventory: inventory, number: reservation.item.item_id)

      expect(result).to be_success
      expect(result.success).to eq(reservation.item)
    end

    it 'fails when the inventory is closed' do
      closed = create(:library_inventory, :closed)
      item = create(:library_item, item_id: 123)

      result = operation.call(inventory: closed, number: item.item_id)

      expect(result).to be_failure
      expect(result.failure).to eq([:inventory_closed, closed])
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'fails when there is no current inventory' do
      item = create(:library_item, item_id: 123)

      result = operation.call(number: item.item_id)

      expect(result).to be_failure
      expect(result.failure).to eq([:no_inventory])
    end
  end
end
