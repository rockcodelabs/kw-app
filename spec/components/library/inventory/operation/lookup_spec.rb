# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Lookup do
  subject(:operation) { described_class.new }

  describe '#call' do
    it 'returns an item for a known physical number without recording a check' do
      item = create(:library_item, item_id: 123)

      result = operation.call(number: '123')

      expect(result).to be_success
      expect(result.success).to eq(item)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'returns unknown_number when no item has the number' do
      result = operation.call(number: 999)

      expect(result).to be_failure
      expect(result.failure).to eq([:unknown_number, 999])
    end

    it 'keeps a non-numeric value in the unknown_number failure' do
      result = operation.call(number: 'abc')

      expect(result).to be_failure
      expect(result.failure).to eq([:unknown_number, 'abc'])
    end

    it 'returns candidates ordered by id when the number is ambiguous' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)

      result = operation.call(number: 302)

      expect(result).to be_failure
      expect(result.failure).to eq([:ambiguous_number, [first, second]])
    end

    it 'returns an explicitly selected candidate' do
      create(:library_item, item_id: 302)
      selected = create(:library_item, item_id: 302)

      result = operation.call(number: 302, selected_item_id: selected.id)

      expect(result).to be_success
      expect(result.success).to eq(selected)
    end

    it 'rejects a selection outside the candidates' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)
      other = create(:library_item, item_id: 303)

      result = operation.call(number: 302, selected_item_id: other.id)

      expect(result).to be_failure
      expect(result.failure).to eq([:invalid_selection, [first, second]])
    end
  end
end
