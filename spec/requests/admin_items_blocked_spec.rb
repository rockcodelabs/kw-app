# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin items: blocked flag', type: :request do
  let(:keeper) { create(:user, :with_reservations_role, :with_membership, :with_profile) }
  let!(:item) { create(:item, display_name: 'Czekan Do Blokowania', rentable_id: 777) }

  before { sign_in keeper }

  it 'shows the "Zablokowane" column and no "Wolno?" any more' do
    get admin_items_path

    expect(response.body).to include('Zablokowane')
    expect(response.body).not_to include('Wolno?')
    expect(response.body).to include(toggle_blocked_admin_item_path(item))
  end

  it 'toggles the blocked flag' do
    put toggle_blocked_admin_item_path(item)
    expect(item.reload).to be_blocked

    put toggle_blocked_admin_item_path(item)
    expect(item.reload).not_to be_blocked
  end

  it 'renders the edit and show pages' do
    get edit_admin_item_path(item)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Zablokowane')

    get admin_item_path(item)
    expect(response).to have_http_status(:ok)
  end

  it 'creates an item with the blocked flag' do
    post admin_items_path, params: {
      admin_items_form: { display_name: 'Raki Nowe', rentable_id: 778, cost: 5, owner: 0, blocked: '1' }
    }

    expect(Db::Item.find_by(display_name: 'Raki Nowe')).to be_blocked
  end
end
