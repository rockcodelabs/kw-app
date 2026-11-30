# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::Report do
  subject(:operation) { described_class.new }

  describe '#call' do
    let(:inventory) { create(:library_inventory, started_at: 2.hours.ago) }

    it 'splits items into found, lent out, and missing' do
      found = create(:library_item, item_id: 1, created_at: 3.hours.ago)
      lent_out = create(:library_item, item_id: 2, created_at: 3.hours.ago)
      missing = create(:library_item, item_id: 3, created_at: 3.hours.ago)
      create(:library_inventory_check, inventory: inventory, item: found)
      create(:library_item_reservation, item: lent_out)

      report = operation.call(inventory: inventory).success

      expect(report[:found]).to contain_exactly(found)
      expect(report[:lent_out]).to contain_exactly(lent_out)
      expect(report[:missing]).to contain_exactly(missing)
    end

    it 'classifies a checked lent-out item as found, not lent out' do
      item = create(:library_item, created_at: 3.hours.ago)
      create(:library_item_reservation, item: item)
      create(:library_inventory_check, inventory: inventory, item: item)

      report = operation.call(inventory: inventory).success

      expect(report[:found]).to contain_exactly(item)
      expect(report[:lent_out]).to be_empty
      expect(report[:missing]).to be_empty
    end

    it 'reports every record involved in a duplicated physical number' do
      first = create(:library_item, item_id: 302, created_at: 3.hours.ago)
      second = create(:library_item, item_id: 302, created_at: 3.hours.ago)
      create(:library_item, item_id: 303, created_at: 3.hours.ago)

      report = operation.call(inventory: inventory).success

      expect(report[:duplicates]).to contain_exactly(first, second)
    end

    it 'reports items created during the round as added' do
      old_item = create(:library_item, created_at: 3.hours.ago)
      added = create(:library_item, created_at: 1.hour.ago)

      report = operation.call(inventory: inventory).success

      expect(report[:added]).to contain_exactly(added)
      expect(report[:added]).not_to include(old_item)
    end

    it 'does not include items created after a closed round in its historical report' do
      closed = create(:library_inventory, :closed, started_at: 3.days.ago, closed_at: 2.days.ago)
      create(:library_item, created_at: 1.day.ago)

      report = operation.call(inventory: closed).success

      expect(report.values_at(:found, :lent_out, :missing, :duplicates, :added).flatten).to be_empty
    end

    it 'uses the current inventory by default' do
      inventory

      result = operation.call

      expect(result).to be_success
      expect(result.success[:inventory]).to eq(inventory)
    end

    it 'fails when there is no current inventory' do
      result = operation.call

      expect(result).to be_failure
      expect(result.failure).to eq([:no_inventory])
    end
  end
end
