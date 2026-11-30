# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Close do
  subject(:operation) { described_class.new }

  describe '#call' do
    it 'closes the current inventory round' do
      inventory = create(:library_inventory)

      result = operation.call

      expect(result).to be_success
      expect(result.success.reload).to be_closed
      expect(result.success.closed_at).to be_within(5.seconds).of(Time.current)
    end

    it 'closes the specified inventory round' do
      inventory = create(:library_inventory)

      expect(operation.call(inventory: inventory).success).to eq(inventory)
      expect(inventory.reload).to be_closed
    end

    it 'is idempotent for an already closed round' do
      closed_at = 1.day.ago
      inventory = create(:library_inventory, :closed, closed_at: closed_at)

      result = operation.call(inventory: inventory)

      expect(result).to be_success
      expect(inventory.reload.closed_at).to be_within(1.second).of(closed_at)
    end

    it 'fails when there is no current inventory round' do
      result = operation.call

      expect(result).to be_failure
      expect(result.failure).to eq([:no_inventory])
    end
  end
end
