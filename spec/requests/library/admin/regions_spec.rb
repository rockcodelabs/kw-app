# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library region (shelf) administration', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:page) { Nokogiri::HTML(response.body) }

  def checkbox(country)
    page.at_css("input[type=checkbox][name='region[countries][]'][value='#{country}']")
  end

  describe 'authorization' do
    it 'sends a guest to the sign-in page' do
      get admin_regions_path

      expect(response).to have_http_status(:found)
      expect(response.location).to include('sign_in')
    end

    it 'keeps out a signed-in user without the library role, on every action' do
      sign_in create(:user)
      region = create(:library_region)

      get admin_regions_path
      expect(response).to redirect_to(root_path)
      get new_admin_region_path
      expect(response).to redirect_to(root_path)
      post admin_regions_path, params: { region: { name: 'X', shelf_number: 1 } }
      expect(response).to redirect_to(root_path)
      get edit_admin_region_path(region)
      expect(response).to redirect_to(root_path)
      patch admin_region_path(region), params: { region: { name: 'Y' } }
      expect(response).to redirect_to(root_path)
      delete admin_region_path(region)
      expect(response).to redirect_to(root_path)

      expect(Library::RegionRecord.pluck(:name)).to eq([region.name])
    end

    it 'does not treat the admin role as the library role' do
      sign_in create(:user, :admin)

      get admin_regions_path

      expect(response).to redirect_to(root_path)
    end
  end

  context 'as a librarian' do
    before { sign_in librarian }

    describe 'GET /admin/regions' do
      it 'says there are no shelves yet' do
        get admin_regions_path

        expect(response).to have_http_status(:ok)
        expect(page.text).to include('Nie ma jeszcze żadnej półki')
        expect(page.at_css("a[href='#{new_admin_region_path}']")).to be_present
      end

      it 'lists the shelves in shelf order with their countries and number of books' do
        balkans = create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania])
        poland = create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska])
        other = create(:library_region, name: 'Różne', shelf_number: 11)
        create_list(:library_item, 3, :guide, shelf: balkans)

        get admin_regions_path

        rows = page.css('li.library-list__item')
        expect(rows.map { |row| row.at_css('strong').text }).to eq(['Półka 2 · Polska', 'Półka 4 · Bałkany', 'Półka 11 · Różne'])
        expect(rows[0].text).to include('Polska')
        expect(rows[1].text).to include('Serbia', 'Albania', 'Książek: 3')
        expect(rows[2].text).to include('bez krajów')
        expect(page.at_css("a[href='#{edit_admin_region_path(poland)}']")).to be_present
        expect(page.at_css("form[action='#{admin_region_path(other)}'] input[name=_method][value=delete]")).to be_present
      end

      it 'lists the catalog countries that are on no shelf' do
        create(:library_region, countries: Library::Catalog::COUNTRIES - %w[Słowenia Gruzja])

        get admin_regions_path

        expect(page.text).to include('Kraje bez półki')
        expect(page.at_css('.library-countries-without-region').text).to include('Słowenia', 'Gruzja')
        expect(page.at_css('.library-countries-without-region').text).not_to include('Polska')
      end

      it 'does not show the list of free countries when every country has a shelf' do
        create(:library_region, countries: Library::Catalog::COUNTRIES)

        get admin_regions_path

        expect(page.at_css('.library-countries-without-region')).to be_nil
      end

      it 'is linked from the library header' do
        get admin_regions_path

        expect(page.at_css("nav a[href='#{admin_regions_path}']")&.text).to eq('Półki')
      end
    end

    describe 'GET /admin/regions/new' do
      it 'shows an empty form with the next free shelf number and every catalog country as a checkbox' do
        create(:library_region, shelf_number: 7)

        get new_admin_region_path

        expect(response).to have_http_status(:ok)
        expect(page.at_css('input[name="region[name]"]')['value']).to be_blank
        expect(page.at_css('input[name="region[shelf_number]"]')['value']).to eq('8')
        expect(page.css("input[type=checkbox][name='region[countries][]']").map { |box| box['value'] })
          .to eq(Library::Catalog::COUNTRIES)
      end

      it 'disables the countries of other shelves and names the shelf' do
        create(:library_region, name: 'Bałkany', countries: %w[Serbia])

        get new_admin_region_path

        expect(checkbox('Serbia')['disabled']).to be_present
        expect(page.text).to include('Serbia (Bałkany)')
        expect(checkbox('Albania')['disabled']).to be_nil
      end
    end

    describe 'POST /admin/regions' do
      let(:params) { { region: { name: 'Bałkany', shelf_number: '4', countries: ['', 'Serbia', 'Albania'] } } }

      it 'creates the shelf with its countries and goes back to the list' do
        expect { post admin_regions_path, params: params }.to change(Library::RegionRecord, :count).by(1)

        expect(response).to redirect_to(admin_regions_path)
        expect(flash[:notice]).to eq('Dodano półkę: Półka 4 · Bałkany')
        region = Library::RegionRecord.find_by!(name: 'Bałkany')
        expect(region.shelf_number).to eq(4)
        expect(region.countries).to eq(%w[Serbia Albania])
      end

      it 'creates a shelf without countries' do
        post admin_regions_path, params: { region: { name: 'Różne', shelf_number: '11', countries: [''] } }

        expect(response).to redirect_to(admin_regions_path)
        expect(Library::RegionRecord.find_by!(name: 'Różne').countries).to eq([])
      end

      it 're-renders the form with 422, the messages and what was typed when the data is invalid' do
        post admin_regions_path, params: { region: { name: ' ', shelf_number: '4', countries: ['Serbia'] } }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(page.at_css('.library-errors[role=alert]').text).to include('Nazwa nie może być puste')
        expect(page.at_css('input[name="region[shelf_number]"]')['value']).to eq('4')
        expect(checkbox('Serbia')['checked']).to be_present
        expect(Library::RegionRecord.count).to eq(0)
      end

      it 'rejects a duplicate shelf number with a readable message' do
        create(:library_region, shelf_number: 4)

        post admin_regions_path, params: params

        expect(response).to have_http_status(:unprocessable_entity)
        expect(page.at_css('.library-errors').text).to include('Numer półki jest już używany przez inny region')
      end

      it 'rejects a country that is already on another shelf, naming it' do
        create(:library_region, name: 'Włochy i spółka', countries: %w[Albania])

        post admin_regions_path, params: params

        expect(response).to have_http_status(:unprocessable_entity)
        expect(page.at_css('.library-errors').text).to include('Kraj Albania jest już w regionie Włochy i spółka')
        expect(Library::RegionRecord.pluck(:name)).to eq(['Włochy i spółka'])
      end

      it 'ignores a country that is not in the catalog by refusing the whole shelf' do
        post admin_regions_path, params: { region: { name: 'X', shelf_number: '5', countries: ['Atlantyda'] } }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(page.at_css('.library-errors').text).to include('zawiera nieznane kraje: Atlantyda')
      end

      it 'does not mass-assign anything outside name, shelf number and countries' do
        post admin_regions_path, params: { region: { name: 'X', shelf_number: '5', id: 999, created_at: '2000-01-01' } }

        expect(Library::RegionRecord.find_by!(name: 'X').id).not_to eq(999)
      end
    end

    describe 'GET /admin/regions/:id/edit' do
      let!(:region) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania]) }

      it 'fills the form with the shelf and checks its countries' do
        create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska])

        get edit_admin_region_path(region)

        expect(page.at_css('input[name="region[name]"]')['value']).to eq('Bałkany')
        expect(page.at_css('input[name="region[shelf_number]"]')['value']).to eq('4')
        expect(checkbox('Serbia')['checked']).to be_present
        expect(checkbox('Serbia')['disabled']).to be_nil
        expect(checkbox('Rumunia')['checked']).to be_nil
        expect(checkbox('Polska')['disabled']).to be_present
        expect(page.text).to include('Polska (Polska)')
      end

      it 'redirects with a message for an unknown shelf' do
        get edit_admin_region_path(id: 999_999)

        expect(response).to have_http_status(:found)
        expect(flash[:alert]).to be_present
      end
    end

    describe 'PATCH /admin/regions/:id' do
      let!(:region) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania]) }

      it 'changes the name, the shelf number and the countries' do
        patch admin_region_path(region), params: { region: { name: 'Bałkany Zachodnie', shelf_number: '5', countries: ['', 'Albania', 'Chorwacja'] } }

        expect(response).to redirect_to(admin_regions_path)
        expect(flash[:notice]).to eq('Zapisano półkę: Półka 5 · Bałkany Zachodnie')
        region.reload
        expect(region.name).to eq('Bałkany Zachodnie')
        expect(region.shelf_number).to eq(5)
        expect(region.countries).to match_array(%w[Albania Chorwacja])
      end

      it 'removes every country when none is checked' do
        patch admin_region_path(region), params: { region: { name: 'Bałkany', shelf_number: '4', countries: [''] } }

        expect(region.reload.countries).to eq([])
      end

      it 're-renders with 422 and keeps the stored shelf when the data is invalid' do
        create(:library_region, shelf_number: 9)

        patch admin_region_path(region), params: { region: { shelf_number: '9' } }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(page.at_css('.library-errors').text).to include('Numer półki jest już używany')
        expect(region.reload.shelf_number).to eq(4)
      end
    end

    describe 'DELETE /admin/regions/:id' do
      let!(:region) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia]) }

      it 'deletes an empty shelf with its countries' do
        expect { delete admin_region_path(region) }.to change(Library::RegionRecord, :count).by(-1)

        expect(response).to redirect_to(admin_regions_path)
        expect(response).to have_http_status(:see_other)
        expect(flash[:notice]).to eq('Usunięto półkę: Półka 4 · Bałkany')
        expect(Library::RegionCountryRecord.count).to eq(0)
      end

      it 'refuses while guides are on the shelf, with their number in the message' do
        create_list(:library_item, 2, :guide, shelf: region)

        expect { delete admin_region_path(region) }.not_to change(Library::RegionRecord, :count)

        expect(response).to redirect_to(admin_regions_path)
        expect(flash[:alert]).to eq('Na tej półce stoją jeszcze książki (2). Przenieś je na inną półkę i spróbuj ponownie.')
        expect(region.reload.countries).to eq(%w[Serbia])
      end
    end
  end
end
