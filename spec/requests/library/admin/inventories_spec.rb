# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory administration', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:outsider) { create(:user) }
  let(:admin_without_library_role) { create(:user, :admin) }

  describe 'authorization' do
    it 'requires authentication' do
      get admin_inventories_path, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'forbids a signed-in user without the library role' do
      sign_in outsider

      get admin_inventories_path, as: :json

      expect(response).to have_http_status(:forbidden)
    end

    it 'does not treat the admin role as the library role' do
      sign_in admin_without_library_role

      get admin_inventories_path, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /admin/inventories' do
    it 'lists rounds and identifies the current one' do
      closed = create(:library_inventory, :closed)
      current = create(:library_inventory)
      sign_in librarian

      get admin_inventories_path, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('current', 'id')).to eq(current.id)
      expect(response.parsed_body['inventories'].pluck('id')).to contain_exactly(closed.id, current.id)
    end
  end

  describe 'POST /admin/inventories' do
    before { sign_in librarian }

    it 'starts a round' do
      expect do
        post admin_inventories_path, params: { inventory: { name: 'Inwentaryzacja 2026' } }, as: :json
      end.to change(Library::InventoryRecord, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig('inventory', 'name')).to eq('Inwentaryzacja 2026')
      expect(Library::InventoryRecord.last).to be_in_progress
    end

    it 'rejects a blank name' do
      post admin_inventories_path, params: { inventory: { name: ' ' } }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('invalid')
      expect(Library::InventoryRecord.count).to eq(0)
    end

    it 'returns the current round when another round is already open' do
      current = create(:library_inventory)

      post admin_inventories_path, params: { inventory: { name: 'Druga' } }, as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['error']).to eq('already_in_progress')
      expect(response.parsed_body.dig('inventory', 'id')).to eq(current.id)
      expect(Library::InventoryRecord.count).to eq(1)
    end

    it 'redirects HTML requests to the started round' do
      post admin_inventories_path, params: { inventory: { name: 'Inwentaryzacja 2026' } }

      expect(response).to redirect_to(admin_inventory_path(Library::InventoryRecord.last))
    end
  end

  describe 'GET /admin/inventories/:id' do
    it 'returns the round and check count' do
      inventory = create(:library_inventory)
      create(:library_inventory_check, inventory: inventory)
      sign_in librarian

      get admin_inventory_path(inventory), as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('inventory', 'id')).to eq(inventory.id)
      expect(response.parsed_body['check_count']).to eq(1)
    end
  end

  describe 'PATCH /admin/inventories/:id/close' do
    it 'closes the round' do
      inventory = create(:library_inventory)
      sign_in librarian

      patch close_admin_inventory_path(inventory), as: :json

      expect(response).to have_http_status(:ok)
      expect(inventory.reload).to be_closed
      expect(response.parsed_body.dig('inventory', 'state')).to eq('closed')
    end
  end

  describe 'GET /admin/inventories/:id/report' do
    it 'returns the report categories' do
      inventory = create(:library_inventory, started_at: 2.hours.ago)
      found = create(:library_item, item_id: 1, created_at: 3.hours.ago)
      lent_out = create(:library_item, item_id: 2, created_at: 3.hours.ago)
      missing = create(:library_item, item_id: 3, created_at: 3.hours.ago)
      added = create(:library_item, item_id: 4, created_at: 1.hour.ago)
      create(:library_inventory_check, inventory: inventory, item: found)
      create(:library_item_reservation, item: lent_out)
      sign_in librarian

      get report_admin_inventory_path(inventory), as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['found'].pluck('id')).to contain_exactly(found.id)
      expect(response.parsed_body['lent_out'].pluck('id')).to contain_exactly(lent_out.id)
      expect(response.parsed_body['missing'].pluck('id')).to contain_exactly(missing.id, added.id)
      expect(response.parsed_body['added'].pluck('id')).to contain_exactly(added.id)
    end
  end
end
