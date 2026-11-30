# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory phone flow', type: :request do
  let(:librarian) { create(:user, :with_library_role) }

  before { sign_in librarian }

  describe 'round start and navigation' do
    it 'renders a start form when no round is open' do
      get admin_inventories_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Rozpocznij inwentaryzację')
      expect(response.body).to include(admin_inventories_path)
      expect(response.body).to include('name="inventory[name]"')
      expect(response.body).not_to include('application.js')
    end

    it 'redirects to the current round' do
      inventory = create(:library_inventory)

      get admin_inventories_path

      expect(response).to redirect_to(admin_inventory_path(inventory))
    end

    it 're-renders a blank round name with inline errors' do
      post admin_inventories_path, params: { inventory: { name: ' ' } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Nazwa')
      expect(response.body).to include('nie może być puste')
    end

    it 'starts a round with a 303 redirect' do
      post admin_inventories_path, params: { inventory: { name: 'Inwentaryzacja 2026' } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(admin_inventory_path(Library::InventoryRecord.last))
    end

    it 'renders the mobile round screen' do
      inventory = create(:library_inventory)

      get admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Znajdź książkę')
      expect(response.body).to include('inputmode="numeric"')
      expect(response.body).to include('enterkeyhint="search"')
      expect(response.body).to include(lookup_admin_inventory_path(inventory))
    end
  end

  describe 'side-effect-free lookup' do
    let(:inventory) { create(:library_inventory) }

    it 'previews a known item without marking it found' do
      item = create(:library_item, item_id: 123, title: 'Tatry zimą')

      get lookup_admin_inventory_path(inventory), params: { number: 123 }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Tatry zimą')
      expect(response.body).to include('Oznacz jako znalezioną')
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'offers the new-book form for an unknown number' do
      get lookup_admin_inventory_path(inventory), params: { number: 999 }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Nie znaleziono książki o numerze 999')
      expect(response.body).to include('Dodaj nową książkę')
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'renders an ambiguous-number picker without marking either item' do
      first = create(:library_item, item_id: 302, title: 'Pierwszy kandydat')
      second = create(:library_item, item_id: 302, title: 'Drugi kandydat')

      get lookup_admin_inventory_path(inventory), params: { number: 302 }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Pierwszy kandydat', 'Drugi kandydat')
      expect(response.body).to include(
        ERB::Util.html_escape(lookup_admin_inventory_path(inventory, number: 302, selected_item_id: first.id)),
        ERB::Util.html_escape(lookup_admin_inventory_path(inventory, number: 302, selected_item_id: second.id))
      )
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'previews the selected ambiguous candidate without marking it found' do
      create(:library_item, item_id: 302, title: 'Pierwszy kandydat')
      selected = create(:library_item, item_id: 302, title: 'Wybrany kandydat')

      get lookup_admin_inventory_path(inventory),
          params: { number: 302, selected_item_id: selected.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Wybrany kandydat')
      expect(response.body).to include('Oznacz jako znalezioną')
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'redirects a closed round to its report' do
      closed = create(:library_inventory, :closed)

      get lookup_admin_inventory_path(closed), params: { number: 123 }

      expect(response).to redirect_to(report_admin_inventory_path(closed))
    end
  end

  describe 'explicit mark found' do
    it 'marks the previewed item and redirects with 303 to its confirmation' do
      inventory = create(:library_inventory)
      item = create(:library_item, item_id: 123, title: 'Tatry zimą')

      post admin_inventory_checks_path(inventory), params: { number: 123 }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
      expect(inventory.checked_items).to contain_exactly(item)

      follow_redirect!
      expect(response.body).to include('Oznaczono jako znalezioną', 'Tatry zimą')
    end
  end

  describe 'new book' do
    let(:inventory) { create(:library_inventory) }

    it 're-renders validation errors with 422' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: '', doc_type: 'book' } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Dodaj nową książkę')
      expect(response.body).to include('Tytuł')
      expect(response.body).to include('nie może być puste')
      expect(Library::ItemRecord.count).to eq(0)
    end

    it 'creates, checks, and confirms the new item with a 303 redirect' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: 'Nowa książka', doc_type: 'book' } }

      item = Library::ItemRecord.last
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
      expect(inventory.checked_items).to contain_exactly(item)
    end
  end

  describe 'closed round' do
    let(:inventory) { create(:library_inventory, :closed) }

    it 'renders the report page' do
      get report_admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Raport inwentaryzacji')
    end

    it 'redirects a check attempt to the report' do
      item = create(:library_item, item_id: 123)

      post admin_inventory_checks_path(inventory), params: { number: item.item_id }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(report_admin_inventory_path(inventory))
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'redirects a new-item attempt to the report' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: 'Za późno', doc_type: 'book' } }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(report_admin_inventory_path(inventory))
      expect(Library::ItemRecord.count).to eq(0)
    end
  end
end
