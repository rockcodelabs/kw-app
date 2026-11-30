# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory checks administration', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:outsider) { create(:user) }
  let(:inventory) { create(:library_inventory) }

  describe 'authorization' do
    it 'forbids a signed-in user without the library role' do
      item = create(:library_item, item_id: 123)
      sign_in outsider

      post admin_inventory_checks_path(inventory), params: { number: item.item_id }, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end
  end

  describe 'POST /admin/inventories/:inventory_id/checks' do
    before { sign_in librarian }

    it 'records a known physical number' do
      item = create(:library_item, item_id: 123)

      post admin_inventory_checks_path(inventory), params: { number: '123', note: 'Dolna półka' }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('item', 'id')).to eq(item.id)
      expect(inventory.checks.find_by(item: item).note).to eq('Dolna półka')
    end

    it 'is idempotent when submitted twice' do
      item = create(:library_item, item_id: 123)
      post admin_inventory_checks_path(inventory), params: { number: item.item_id }, as: :json

      expect do
        post admin_inventory_checks_path(inventory), params: { number: item.item_id }, as: :json
      end.not_to change(Library::InventoryCheckRecord, :count)

      expect(response).to have_http_status(:ok)
    end

    it 'returns not found for an unknown physical number' do
      post admin_inventory_checks_path(inventory), params: { number: 999 }, as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body['error']).to eq('unknown_number')
    end

    it 'returns both candidates for an ambiguous physical number' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)

      post admin_inventory_checks_path(inventory), params: { number: 302 }, as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['error']).to eq('ambiguous_number')
      expect(response.parsed_body['candidates'].pluck('id')).to eq([first.id, second.id])
    end

    it 'records the selected ambiguous candidate' do
      create(:library_item, item_id: 302)
      selected = create(:library_item, item_id: 302)

      post admin_inventory_checks_path(inventory),
           params: { number: 302, selected_item_id: selected.id }, as: :json

      expect(response).to have_http_status(:ok)
      expect(inventory.checked_items).to contain_exactly(selected)
    end

    it 'rejects checks on a closed round' do
      closed = create(:library_inventory, :closed)
      item = create(:library_item, item_id: 123)

      post admin_inventory_checks_path(closed), params: { number: item.item_id }, as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['error']).to eq('inventory_closed')
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'redirects an HTML success to the round confirmation' do
      item = create(:library_item, item_id: 123)

      post admin_inventory_checks_path(inventory), params: { number: item.item_id }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
    end
  end

  describe 'POST /admin/inventories/:inventory_id/checks/create_item' do
    before { sign_in librarian }

    it 'creates a new item with the next number and checks it' do
      create(:library_item, item_id: 44)

      expect do
        post create_item_admin_inventory_checks_path(inventory),
             params: { item: { title: 'Nowa książka', doc_type: 'book', item_id: 999 } }, as: :json
      end.to change(Library::ItemRecord, :count).by(1)
        .and change(Library::InventoryCheckRecord, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig('item', 'number')).to eq(45)
      expect(Library::ItemRecord.last.item_id).to eq(45)
    end

    it 'returns validation errors without creating an item' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: '', doc_type: 'book' } }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('invalid')
      expect(Library::ItemRecord.count).to eq(0)
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end
  end
end
