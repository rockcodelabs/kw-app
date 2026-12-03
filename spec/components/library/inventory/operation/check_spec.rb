# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Check do
  subject(:operation) { described_class.new }

  let(:inventory) { create(:library_inventory) }

  describe '#call' do
    it 'stores the label state together with the check' do
      item = create(:library_item, item_id: 123)

      result = operation.call(inventory: inventory, number: 123, label_status: 'needed', flag_needed: '1')

      expect(result).to be_success
      expect(inventory.checked_items).to contain_exactly(item)
      expect(item.reload).to be_label_needed
      expect(item.flag_needed).to be(true)
    end

    it 'rejects an invalid label status without recording a check' do
      create(:library_item, item_id: 123)

      result = operation.call(inventory: inventory, number: 123, label_status: 'lost')

      expect(result.failure).to eq(:invalid_label_status)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'adds countries given as a String or an Array without duplicating them' do
      item = create(:library_item, item_id: 123, countries: ['Polska'])

      expect(operation.call(inventory: inventory, number: 123, country: 'Czechy')).to be_success
      expect(operation.call(inventory: inventory, number: 123, country: ['', 'Polska', 'Słowacja', 'Słowacja'])).to be_success

      expect(item.reload.countries).to eq(%w[Polska Czechy Słowacja])
    end

    it 'rejects an unknown country in an Array before recording anything' do
      item = create(:library_item, item_id: 123)

      result = operation.call(inventory: inventory, number: 123, country: %w[Polska Atlantyda],
                              label_status: 'needed', flag_needed: '1')

      expect(result.failure).to eq(:invalid_country)
      expect(Library::InventoryCheckRecord.count).to eq(0)
      item.reload
      expect(item.countries).to eq([])
      expect(item.flag_needed).to be(false)
      expect(item).to be_label_unknown
    end

    it 'leaves the label state alone when none is submitted' do
      item = create(:library_item, item_id: 123)
      item.update_columns(label_status: :present)

      operation.call(inventory: inventory, number: 123)

      expect(item.reload).to be_label_present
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
