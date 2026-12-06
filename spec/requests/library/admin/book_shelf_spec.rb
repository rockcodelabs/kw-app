# frozen_string_literal: true

require 'rails_helper'

# The shelf (region) card, the countries suggested by the shelf and the "Rok wydania" card of the book screen,
# and the two endpoints behind them.
RSpec.describe 'Library inventory book screen: shelf and year', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:page) { Nokogiri::HTML(response.body) }
  let!(:balkans) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia Albania Rumunia]) }
  let!(:poland) { create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska]) }

  def open_book_screen(item)
    get lookup_admin_inventory_path(inventory, number: item.item_id)
  end

  def shelf_card
    page.at_css('section[aria-labelledby="book-shelf-heading"]')
  end

  def year_card
    page.at_css('section[aria-labelledby="book-year-heading"]')
  end

  def chip_names
    page.css('.library-country-chips button[name="country[]"]').map { |button| button['value'] }
  end

  before { sign_in librarian }

  describe 'shelf card' do
    it 'asks for a shelf when a guide has none, with the shelves as buttons in shelf order' do
      guide = create(:library_item, :guide, item_id: 123)

      open_book_screen(guide)

      expect(response).to have_http_status(:ok)
      expect(shelf_card.at_css('h2').text).to eq('Półka')
      expect(shelf_card.at_css('.library-shelf__current').text).to eq('Nie wybrano półki')
      buttons = shelf_card.css('button[name=region_id]')
      expect(buttons.map(&:text)).to eq(['Półka 2 · Polska', 'Półka 4 · Bałkany'])
      expect(buttons.map { |button| button['value'] }).to eq([poland.id.to_s, balkans.id.to_s])
      expect(buttons.map { |button| button['aria-pressed'] }).to all(eq('false'))
      expect(shelf_card.at_css('form')['action']).to eq(admin_inventory_item_region_path(inventory, guide.id))
      expect(shelf_card.at_css('details').key?('open')).to be(true)
    end

    it 'shows the current shelf big and marks its button, which clears the shelf when tapped again' do
      guide = create(:library_item, :guide, item_id: 123, shelf: balkans)

      open_book_screen(guide)

      expect(shelf_card.at_css('.library-shelf__current').text).to eq('Półka 4 · Bałkany')
      current = shelf_card.at_css('button[aria-pressed=true]')
      expect(current.text).to eq('Półka 4 · Bałkany')
      expect(current['value']).to eq('')
      expect(shelf_card.at_css('details')['open']).to be_nil
    end

    it 'has no shelf card for a book or a magazine' do
      book = create(:library_item, :book, item_id: 123)
      magazine = create(:library_item, :magazine, item_id: 124)

      open_book_screen(book)
      expect(shelf_card).to be_nil
      open_book_screen(magazine)
      expect(shelf_card).to be_nil
    end

    it 'sends the librarian to the shelf administration when there are no shelves yet' do
      Library::RegionRecord.destroy_all
      guide = create(:library_item, :guide, item_id: 123)

      open_book_screen(guide)

      expect(shelf_card.css('button[name=region_id]')).to be_empty
      expect(shelf_card.at_css("a[href='#{admin_regions_path}']")).to be_present
    end
  end

  describe 'countries suggested by the shelf' do
    it 'puts the countries of the shelf first, then the most used ones' do
      guide = create(:library_item, :guide, item_id: 123, shelf: balkans)

      open_book_screen(guide)

      expect(chip_names.first(3)).to eq(%w[Serbia Albania Rumunia])
      expect(chip_names.size).to eq(10)
      expect(page.at_css('.library-country-picker').text).to include('Z półki: Bałkany')
    end

    it 'leaves out the countries the book already has' do
      guide = create(:library_item, :guide, item_id: 123, shelf: balkans, countries: %w[Serbia])

      open_book_screen(guide)

      expect(chip_names.first(2)).to eq(%w[Albania Rumunia])
      expect(chip_names).not_to include('Serbia')
    end

    it 'does not add any country by itself' do
      guide = create(:library_item, :guide, item_id: 123, shelf: balkans)

      open_book_screen(guide)

      expect(guide.reload.countries).to eq([])
    end

    it 'shows every country of a big shelf, the others stay in the "Inny kraj" list' do
      asia = create(:library_region, name: 'Azja', shelf_number: 10,
                                     countries: %w[Nepal Indie Pakistan Chiny Kirgistan Kazachstan Jordania])
      guide = create(:library_item, :guide, item_id: 123, shelf: asia)

      open_book_screen(guide)

      expect(chip_names.first(7)).to eq(%w[Nepal Indie Pakistan Chiny Kirgistan Kazachstan Jordania])
    end

    it 'keeps the usual order for a guide without a shelf and for a book' do
      guide = create(:library_item, :guide, item_id: 123)
      book = create(:library_item, :book, item_id: 124, countries: [])

      open_book_screen(guide)
      expect(chip_names).to eq(Library::ItemRecord.frequent_countries)
      expect(page.at_css('.library-country-picker').text).not_to include('Z półki')
      open_book_screen(book)
      expect(chip_names).to eq(Library::ItemRecord.frequent_countries)
    end
  end

  describe 'year card' do
    it 'is shown for an item without a year, with a numeric field' do
      item = create(:library_item, :guide, item_id: 123, publishment_at: nil)

      open_book_screen(item)

      expect(year_card.at_css('h2').text).to eq('Rok wydania')
      expect(year_card.at_css('form')['action']).to eq(admin_inventory_item_year_path(inventory, item.id))
      field = year_card.at_css('input[name=year]')
      expect(field['type']).to eq('number')
      expect(field['inputmode']).to eq('numeric')
      expect(year_card.at_css("label[for='#{field['id']}']")).to be_present
    end

    it 'is shown for a book too' do
      open_book_screen(create(:library_item, :book, item_id: 123, publishment_at: nil))

      expect(year_card).to be_present
    end

    it 'is gone once the item has a year' do
      open_book_screen(create(:library_item, :guide, item_id: 123, publishment_at: Date.new(1998)))

      expect(year_card).to be_nil
    end

    it 'does not block marking the book found' do
      item = create(:library_item, :guide, item_id: 123, publishment_at: nil)

      post admin_inventory_checks_path(inventory), params: { number: item.item_id, selected_item_id: item.id }

      expect(response).to have_http_status(:see_other)
      expect(inventory.checks.count).to eq(1)
    end
  end

  describe 'AI suggestion from the title' do
    it 'offers the title path on every book screen, with its own disclosure, also without photos' do
      item = create(:library_item, :guide, item_id: 123)

      open_book_screen(item)

      form = page.css("form[action='#{suggest_admin_inventory_item_scans_path(inventory, item.id)}']").find { |candidate| candidate.at_css('input[name=from_title]') }
      expect(form['method']).to eq('post')
      expect(form.at_css('input[name=from_title]')['value']).to eq('1')
      expect(form.css('input[name="scan_ids[]"]')).to be_empty
      expect(form.at_css('input[type=submit]')['value']).to eq('Podpowiedz z tytułu')
      expect(form.text).to include('Wysyła tytuł do OpenAI.')
      expect(response.body).not_to include('Uzupełnij dane z AI')
    end

    it 'keeps the photo path as the first AI form when the book has photos' do
      item = create(:library_item, :guide, item_id: 123)
      create(:library_scan, :cover, item: item)

      open_book_screen(item)

      forms = page.css("form[action='#{suggest_admin_inventory_item_scans_path(inventory, item.id)}']")
      expect(forms.size).to eq(2)
      expect(forms.first.at_css('input[type=submit]')['value']).to eq('Uzupełnij dane z AI')
      expect(forms.last.at_css('input[type=submit]')['value']).to eq('Podpowiedz z tytułu')
    end
  end

  describe 'PATCH region' do
    let(:guide) { create(:library_item, :guide, item_id: 123) }
    let(:book_screen) { lookup_admin_inventory_path(inventory, number: 123, selected_item_id: guide.id) }

    it 'puts the guide on the shelf and returns to its book screen' do
      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: balkans.id }

      expect(response).to redirect_to(book_screen)
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq('Ustawiono półkę: Półka 4 · Bałkany')
      expect(guide.reload.shelf).to eq(balkans)
    end

    it 'takes the guide off the shelf with a blank id' do
      guide.update_columns(region_id: balkans.id)

      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: '' }

      expect(response).to redirect_to(book_screen)
      expect(flash[:notice]).to eq('Zdjęto z półki')
      expect(guide.reload.shelf).to be_nil
    end

    it 'does not touch the countries of the book' do
      guide.update_columns(countries: %w[Polska])

      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: balkans.id }

      expect(guide.reload.countries).to eq(%w[Polska])
    end

    it 'refuses an unknown shelf and keeps the current one' do
      guide.update_columns(region_id: balkans.id)

      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: 999_999 }

      expect(response).to redirect_to(book_screen)
      expect(flash[:alert]).to eq('Wybierz półkę z listy')
      expect(guide.reload.shelf).to eq(balkans)
    end

    it 'refuses a book that is not a guide' do
      book = create(:library_item, :book, item_id: 124)

      patch admin_inventory_item_region_path(inventory, book.id), params: { region_id: balkans.id }

      expect(flash[:alert]).to eq('Półkę ustawia się tylko przewodnikom')
      expect(book.reload.shelf).to be_nil
    end

    it 'returns to the report when the round is closed' do
      closed = create(:library_inventory, :closed)

      patch admin_inventory_item_region_path(closed, guide.id), params: { region_id: balkans.id }

      expect(response).to redirect_to(report_admin_inventory_path(closed))
    end

    it 'keeps out a user without the library role and a guest' do
      sign_out librarian
      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: balkans.id }
      expect(response.location).to include('sign_in')

      sign_in create(:user)
      patch admin_inventory_item_region_path(inventory, guide.id), params: { region_id: balkans.id }
      expect(response).to redirect_to(root_path)

      expect(guide.reload.shelf).to be_nil
    end
  end

  describe 'new book form' do
    let(:item_params) { { title: 'Przewodnik po Serbii', doc_type: 'guide', region_id: balkans.id } }

    it 'offers the shelves in shelf order with an empty first option' do
      get admin_inventory_path(inventory, new_item: 1)

      select = page.at_css('form select[name="item[region_id]"]')
      expect(select).to be_present
      expect(page.at_css("label[for='#{select['id']}']").text).to include('Półka')
      expect(select.css('option').map(&:text)).to eq(['Bez półki', 'Półka 2 · Polska', 'Półka 4 · Bałkany'])
      expect(select.css('option').map { |option| option['value'] }).to eq(['', poland.id.to_s, balkans.id.to_s])
    end

    it 'creates a guide on the chosen shelf' do
      expect do
        post create_item_admin_inventory_checks_path(inventory), params: { item: item_params }
      end.to change(Library::ItemRecord, :count).by(1)

      item = Library::ItemRecord.last
      expect(response).to redirect_to(lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id))
      expect(item.shelf).to eq(balkans)
      expect(item.countries).to eq([])
    end

    it 'creates a guide without a shelf' do
      post create_item_admin_inventory_checks_path(inventory), params: { item: item_params.merge(region_id: '') }

      expect(Library::ItemRecord.last.shelf).to be_nil
    end

    it 're-renders with 422, the message and the shelf list when a book is given a shelf' do
      expect do
        post create_item_admin_inventory_checks_path(inventory), params: { item: item_params.merge(doc_type: 'book') }
      end.not_to change(Library::ItemRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(page.at_css('.library-errors[role=alert]').text).to include('Półkę ma tylko przewodnik')
      expect(page.css('select[name="item[region_id]"] option').size).to eq(3)
    end

    it 'ignores the old free-text region parameter' do
      post create_item_admin_inventory_checks_path(inventory), params: { item: { title: 'Stary', doc_type: 'guide', region: 'Tatry' } }

      expect(Library::ItemRecord.last.region_id).to be_nil
    end

    it 'returns the shelf in the JSON of a created item' do
      post create_item_admin_inventory_checks_path(inventory, format: :json), params: { item: item_params }

      expect(response).to have_http_status(:created)
      expect(response.parsed_body['item']['region_id']).to eq(balkans.id)
      expect(response.parsed_body['item']).not_to have_key('region')
    end
  end

  describe 'PATCH year' do
    let(:item) { create(:library_item, :guide, item_id: 123, publishment_at: nil) }
    let(:book_screen) { lookup_admin_inventory_path(inventory, number: 123, selected_item_id: item.id) }

    it 'saves the year and returns to the book screen' do
      patch admin_inventory_item_year_path(inventory, item.id), params: { year: '1998' }

      expect(response).to redirect_to(book_screen)
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq('Zapisano rok wydania')
      expect(item.reload.publishment_at).to eq(Date.new(1998))
    end

    it 'refuses a blank, text or out-of-range year and writes nothing' do
      ['', ' ', 'abc', '0', '10000', '19.5'].each do |input|
        patch admin_inventory_item_year_path(inventory, item.id), params: { year: input }

        expect(response).to redirect_to(book_screen)
        expect(flash[:alert]).to eq('Wpisz prawidłowy rok wydania (od 1 do 9999)')
      end
      expect(item.reload.publishment_at).to be_nil
    end

    it 'works for a book and keeps out a user without the library role' do
      book = create(:library_item, :book, item_id: 124, publishment_at: nil)
      patch admin_inventory_item_year_path(inventory, book.id), params: { year: '2001' }
      expect(book.reload.publishment_at).to eq(Date.new(2001))

      sign_in create(:user)
      patch admin_inventory_item_year_path(inventory, item.id), params: { year: '1998' }
      expect(response).to redirect_to(root_path)
      expect(item.reload.publishment_at).to be_nil
    end
  end
end
