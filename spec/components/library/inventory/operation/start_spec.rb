# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Start do
  subject(:operation) { described_class.new }

  describe '#call' do
    it 'starts an inventory round' do
      result = operation.call(name: 'Inwentaryzacja 2026')

      expect(result).to be_success
      expect(result.success).to have_attributes(name: 'Inwentaryzacja 2026', state: 'in_progress')
      expect(result.success.started_at).to be_within(5.seconds).of(Time.current)
      expect(Library::InventoryRecord.current).to eq(result.success)
    end

    it 'returns the current round when another one is already in progress' do
      current = create(:library_inventory)

      result = operation.call(name: 'Druga inwentaryzacja')

      expect(result).to be_failure
      expect(result.failure).to eq([:already_in_progress, current])
      expect(Library::InventoryRecord.count).to eq(1)
    end

    it 'returns the invalid record when the name is blank' do
      result = operation.call(name: ' ')

      expect(result).to be_failure
      expect(result.failure.first).to eq(:invalid)
      expect(result.failure.last.errors[:name]).to be_present
      expect(Library::InventoryRecord.count).to eq(0)
    end
  end
end
