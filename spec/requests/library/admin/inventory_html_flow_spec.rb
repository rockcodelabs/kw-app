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

    it 'offers title search before the new-book link for an unknown number' do
      get lookup_admin_inventory_path(inventory), params: { number: 999 }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Nie znaleziono książki o numerze 999')
      expect(Library::InventoryCheckRecord.count).to eq(0)

      page = Nokogiri::HTML(response.body)
      details = page.at_css('details[open]')
      expect(details.at_css('summary').text).to eq('Szukaj po tytule')
      form = details.at_css("form[action='#{lookup_admin_inventory_path(inventory)}'][method='get']")
      expect(form.at_css('label[for="title"]').text).to eq('Tytuł lub autor')
      field = form.at_css('input[type="text"][name="title"]')
      expect(field['inputmode']).to eq('text')
      expect(field['enterkeyhint']).to eq('search')

      new_book_links = 'a[normalize-space()="Nowa książka"]'
      expect(details.xpath("following::#{new_book_links}").map { |link| link['href'] })
        .to eq([admin_inventory_path(inventory, new_item: 1)])
      expect(details.xpath("preceding::#{new_book_links}")).to be_empty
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

  describe 'working screen' do
    let(:inventory) { create(:library_inventory) }
    let(:page) { Nokogiri::HTML(response.body) }

    it 'shows a compact header without a progress bar or the close action' do
      get admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text).to eq(inventory.name)
      expect(page.at_css('a[href="' + report_admin_inventory_path(inventory) + '"]').text).to eq('Raport')
      expect(page.at_css('progress')).to be_nil
      expect(response.body).not_to include(close_admin_inventory_path(inventory))
      expect(response.body).not_to include('Zamknij i pokaż raport')
    end

    it 'counts only the checks made today' do
      create_list(:library_inventory_check, 2, inventory: inventory)
      create(:library_inventory_check, inventory: inventory, checked_at: 2.days.ago)
      create(:library_inventory_check, inventory: create(:library_inventory, :closed), checked_at: Time.current)

      get admin_inventory_path(inventory)

      expect(page.at_css('.library-round-header .library-badge').text).to eq('Dziś: 2')
    end

    it 'shows the print badge only when books await printing' do
      get admin_inventory_path(inventory)

      expect(Nokogiri::HTML(response.body).at_xpath('//a[starts-with(normalize-space(), "Do wydruku")]')).to be_nil

      create(:library_item, label_status: :needed)
      create(:library_item, label_status: :present, flag_needed: true)
      create(:library_item, label_status: :present)

      get admin_inventory_path(inventory)

      refreshed = Nokogiri::HTML(response.body)
      badge = refreshed.at_xpath('//a[starts-with(normalize-space(), "Do wydruku")]')
      expect(badge.text).to eq('Do wydruku: 2')
      expect(badge['href']).to eq(labels_admin_inventory_path(inventory))
      expect(refreshed.at_css('.library-round-header .library-badge').text).to eq('Dziś: 0')
      expect(refreshed.at_xpath('//a[normalize-space()="Raport"]')).to be_present
    end

    it 'lists only the last three checks' do
      4.times do |index|
        create(:library_inventory_check, inventory: inventory, checked_at: (index + 1).minutes.ago)
      end

      get admin_inventory_path(inventory)

      expect(page.css('#recent-checks-heading ~ ul li').size).to eq(3)
    end

    it 'offers a collapsed title search and the new-book link when no lookup was made' do
      get admin_inventory_path(inventory)

      details = page.at_css('details')
      expect(details['open']).to be_nil
      expect(details.at_css('summary').text).to eq('Nie masz numeru? Szukaj po tytule')
      expect(details.at_css('input[name="title"]')).to be_present
      expect(page.at_xpath('//a[normalize-space()="Nowa książka"]')['href'])
        .to eq(admin_inventory_path(inventory, new_item: 1))
      expect(response.body).not_to include('Dodaj książkę bez etykiety')
      expect(page.at_css('.library-sticky-bar')).to be_nil
    end

    it 'shows the new-book form after the new-book link' do
      get admin_inventory_path(inventory, new_item: 1)

      expect(response.body).to include('Dodaj nową książkę')
    end
  end

  describe 'book screen' do
    let(:inventory) { create(:library_inventory) }
    let(:item) { create(:library_item, item_id: 123, title: 'Tatry zimą') }
    let(:page) { Nokogiri::HTML(response.body) }
    let(:tiles) { page.css('section.library-photo-tile') }
    let(:cover_tile) { tiles.find { |tile| tile.at_css('h3').text == 'Okładka' } }
    let(:contents_tile) { tiles.find { |tile| tile.at_css('h3').text == 'Spis treści' } }

    def open_book
      get lookup_admin_inventory_path(inventory), params: { number: item.item_id, selected_item_id: item.id }
    end

    it 'shows the compact book card with the item state' do
      open_book

      card = page.at_css('.library-book-card')
      expect(card.text).to include('Numer 123', 'Tatry zimą', 'Na miejscu')
    end

    it 'does not autofocus the number field on a found book' do
      open_book

      field = page.at_css('input#number')
      expect(field['autofocus']).to be_nil
      expect(field['value']).to eq('123')
    end

    it 'renders empty cover and contents tiles that create scans and return to the book' do
      open_book

      expect(tiles.size).to eq(4) # two key tiles + the two optional add tiles
      { cover_tile => 'cover', contents_tile => 'contents' }.each do |tile, kind|
        form = tile.at_css('form')
        expect(form['action']).to eq(admin_inventory_item_scans_path(inventory, item.id))
        expect(form['method']).to eq('post')
        expect(form['enctype']).to eq('multipart/form-data')
        expect(form['data-scan-upload']).to be_present
        expect(form['data-scan-autosubmit']).to be_present
        expect(form.at_css('input[name="scan[kind]"]')['value']).to eq(kind)
        expect(form.at_css('input[name="return_to"]')['value']).to eq('book')
        expect(form.at_css('input[name="_method"]')).to be_nil

        file = form.at_css('input[type="file"][name="scan[image]"]')
        expect(file['accept']).to eq('image/*')
        expect(file['capture']).to eq('environment')
        expect(form.at_css("label[for='#{file['id']}']").text).to include('Dodaj zdjęcie', '📷')
        expect(form.at_css('noscript').to_html).to include('Zapisz zdjęcie')
      end
    end

    it 'shows the existing cover with a replace form and keeps contents empty' do
      cover = create(:library_scan, :cover, item: item)

      open_book

      form = cover_tile.at_css('form')
      expect(form['action']).to eq(admin_inventory_item_scan_path(inventory, item.id, cover.id))
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="return_to"]')['value']).to eq('book')
      expect(form.at_css('input[name="scan[kind]"]')).to be_nil
      expect(form.at_css('input[type="file"]')['capture']).to eq('environment')
      expect(form.at_css('label img')['src']).to eq(cover.image.url(:thumb))
      expect(form.at_css('label').text).to include('Zmień zdjęcie')

      expect(contents_tile.at_css('input[name="scan[kind]"]')['value']).to eq('contents')
      expect(contents_tile.at_css('form')['action']).to eq(admin_inventory_item_scans_path(inventory, item.id))
    end

    it 'links to all photos and hides the AI action while there are no photos' do
      open_book

      link = page.at_xpath('//a[starts-with(normalize-space(), "Wszystkie zdjęcia")]')
      expect(link.text).to eq('Wszystkie zdjęcia (0/5)')
      expect(link['href']).to eq(admin_inventory_item_scans_path(inventory, item.id))
      expect(response.body).not_to include('Uzupełnij dane z AI')
    end

    it 'offers AI data completion with all scan ids and a disclosure' do
      scans = [create(:library_scan, :cover, item: item), create(:library_scan, item: item)]

      open_book

      form = page.at_css("form[action='#{suggest_admin_inventory_item_scans_path(inventory, item.id)}']")
      expect(form['method']).to eq('post')
      expect(form.css('input[type="hidden"][name="scan_ids[]"]').map { |input| input['value'] })
        .to match_array(scans.map { |scan| scan.id.to_s })
      expect(form.at_css('input[type="submit"]')['value']).to eq('Uzupełnij dane z AI')
      expect(form.text).to include('Wysyła zdjęcia do OpenAI.')
      expect(page.at_xpath('//a[normalize-space()="Wszystkie zdjęcia (2/5)"]')).to be_present
    end

    it 'has a sticky bar that marks the book as found and links to another book' do
      open_book

      bar = page.at_css('.library-sticky-bar')
      form = bar.at_css("form[action='#{admin_inventory_checks_path(inventory)}']")
      expect(form['method']).to eq('post')
      expect(form.at_css('input[name="number"]')['value']).to eq('123')
      expect(form.at_css('input[name="selected_item_id"]')['value']).to eq(item.id.to_s)
      button = form.at_css('button[type="submit"]')
      expect(button['class']).to include('library-button--primary-large')
      expect(button.text).to include('Zgadza się', 'Oznacz jako znalezioną')
      expect(bar.at_xpath('.//a[normalize-space()="Inna książka"]')['href']).to eq(admin_inventory_path(inventory))
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    describe 'more photos' do
      let(:more) { page.at_css('details.library-more-photos') }
      let(:add_tiles) { page.css('section.library-photo-tile--add') }
      let(:limit_text) { 'Limit 5 zdjęć osiągnięty' }

      def add_tile(kind)
        add_tiles.find { |tile| tile.at_css("input[name='scan[kind]']")&.[]('value') == kind }
      end

      it 'collapses the optional area when there are only the two key photos' do
        create(:library_scan, :cover, item: item)
        create(:library_scan, kind: :contents, item: item)

        open_book

        expect(more.at_css('summary').text).to eq('Więcej zdjęć (opcjonalnie)')
        expect(more.has_attribute?('open')).to be(false)
        expect(more.css('.library-extra-scan')).to be_empty
        expect(more.at_css('.library-more-photos__counter').text).to eq('Zdjęcia: 2/5')
        expect(page.css('section.library-photo-tile').size).to eq(4)
      end

      it 'is collapsed with no photos at all and shows the 0/5 counter' do
        open_book

        expect(more.has_attribute?('open')).to be(false)
        expect(more.at_css('.library-more-photos__counter').text).to eq('Zdjęcia: 0/5')
      end

      it 'offers Mapa and Inne camera tiles that always create a new scan and return to the book' do
        open_book

        expect(add_tiles.map { |tile| tile.at_css('h3').text }).to eq(%w[Mapa Inne])
        expect(more.css('section.library-photo-tile--add').size).to eq(2)
        %w[map other].each do |kind|
          form = add_tile(kind).at_css('form')
          expect(form['action']).to eq(admin_inventory_item_scans_path(inventory, item.id))
          expect(form['method']).to eq('post')
          expect(form['enctype']).to eq('multipart/form-data')
          expect(form['data-scan-upload']).to be_present
          expect(form['data-scan-autosubmit']).to be_present
          expect(form.at_css('input[name="_method"]')).to be_nil
          expect(form.at_css('input[name="scan[kind]"]')['value']).to eq(kind)
          expect(form.at_css('input[name="return_to"]')['value']).to eq('book')
          file = form.at_css('input[type="file"][name="scan[image]"]')
          expect(file['accept']).to eq('image/*')
          expect(file['capture']).to eq('environment')
          expect(file['required']).to be_present
          expect(file['id']).to eq("scan-add-#{kind}")
          expect(form.at_css("label[for='#{file['id']}']").text).to include('Dodaj zdjęcie', '📷')
          expect(form.at_css('noscript').to_html).to include('Zapisz zdjęcie')
        end
        ids = page.css('[id]').map { |node| node['id'] }
        expect(ids).to eq(ids.uniq)
      end

      it 'creates a new map scan from the add tile even when one already exists' do
        existing = create(:library_scan, kind: :map, item: item)

        open_book

        form = add_tile('map').at_css('form')
        expect(form['action']).to eq(admin_inventory_item_scans_path(inventory, item.id))
        expect(form.at_css('input[name="_method"]')).to be_nil
        expect(form.at_css('label img')).to be_nil
        expect(existing).to be_persisted
      end

      it 'opens the area and lists thumbnails with the kind for every extra scan' do
        create(:library_scan, :cover, item: item)
        create(:library_scan, kind: :contents, item: item)
        extra_contents = create(:library_scan, kind: :contents, item: item)
        map = create(:library_scan, kind: :map, item: item)

        open_book

        expect(more.has_attribute?('open')).to be(true)
        extras = more.css('.library-extra-scan')
        expect(extras.map { |extra| extra.at_css('.library-extra-scan__kind').text }).to eq(['Spis treści', 'Mapa'])
        expect(extras.map { |extra| extra.at_css('img')['src'] }).to eq([extra_contents, map].map { |scan| scan.image.url(:thumb) })
        expect(extras.map { |extra| extra.at_css('img')['alt'] }).to all(include('dodatkowe zdjęcie'))
        expect(more.at_css('.library-more-photos__counter').text).to eq('Zdjęcia: 4/5')
        expect(add_tiles.size).to eq(2)
      end

      it 'keeps the add tiles and the counter while below the limit' do
        create(:library_scan, kind: :map, item: item)

        open_book

        expect(more.has_attribute?('open')).to be(true)
        expect(more.at_css('.library-more-photos__counter').text).to eq('Zdjęcia: 1/5')
        expect(add_tiles.size).to eq(2)
        expect(more.text).not_to include(limit_text)
      end

      it 'hides the add tiles and shows the limit text at five scans' do
        create(:library_scan, :cover, item: item)
        create(:library_scan, kind: :contents, item: item)
        create_list(:library_scan, 3, kind: :other, item: item)

        open_book

        expect(more.has_attribute?('open')).to be(true)
        expect(more.at_css('.library-more-photos__counter').text).to eq('Zdjęcia: 5/5')
        expect(more.at_css('.library-callout').text).to include(limit_text)
        expect(add_tiles).to be_empty
        expect(more.css('.library-extra-scan').size).to eq(3)
        expect(page.at_xpath('//a[normalize-space()="Wszystkie zdjęcia (5/5)"]')['href'])
          .to eq(admin_inventory_item_scans_path(inventory, item.id))
      end

      it 'does not offer an upload for a missing key photo at the limit' do
        create_list(:library_scan, 5, kind: :other, item: item)

        open_book

        expect(page.css('form[data-scan-autosubmit]')).to be_empty
        expect(cover_tile.text).to include(limit_text)
        expect(contents_tile.text).to include(limit_text)
      end
    end

    describe 'label state' do
      let(:fieldset) { page.at_css('fieldset.library-fieldset') }
      let(:picker) { page.at_css('fieldset.library-country-picker') }
      let(:default_countries) { Library::ItemRecord::DEFAULT_FREQUENT_COUNTRIES }
      let(:form_id) { page.at_css('.library-sticky-bar form')['id'] }

      def selected_state
        fieldset.css('input[type="radio"][name="label_status"]').select { |radio| radio['checked'] }.map { |radio| radio['value'] }
      end

      it 'renders the Etykieta fieldset with two radio chips and a flag checkbox' do
        open_book

        expect(fieldset.at_css('legend').text).to eq('Etykieta')
        chips = fieldset.css('label.library-chip')
        expect(chips.map { |chip| chip.text.strip }).to eq(['Etykieta jest', 'Brak etykiety, do wydruku'])
        expect(fieldset.text).to include('Na fladze drukuje się kod kraju, np. PL.')
        expect(chips.map { |chip| chip.at_css('input[type="radio"]')['value'] }).to eq(%w[present needed])
        expect(fieldset.at_css('input[type="hidden"][name="flag_needed"]')['value']).to eq('0')
        expect(fieldset.at_css('input[type="checkbox"][name="flag_needed"]')['value']).to eq('1')
        expect(fieldset.at_css('label.library-checkbox').text.strip).to eq('Dodatkowo: flaga kraju do wydruku')
      end

      it 'attaches every input to the sticky check form' do
        open_book

        expect(form_id).to be_present
        inputs = fieldset.css('input')
        expect(inputs.size).to eq(4)
        expect(page.css('input[name="country[]"], select[name="country[]"]').map { |node| node['form'] }.uniq)
          .to eq([form_id])
        expect(inputs.map { |input| input['form'] }.uniq).to eq([form_id])
        expect(page.css("##{form_id}").size).to eq(1)
        expect(fieldset.ancestors('form')).to be_empty
        ids = page.css('[id]').map { |node| node['id'] }
        expect(ids).to eq(ids.uniq)
      end

      it 'preselects Etykieta jest for an unknown label state' do
        item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('unknown'))

        open_book

        expect(selected_state).to eq(%w[present])
        expect(fieldset.at_css('input[type="checkbox"]')['checked']).to be_nil
        expect(page.at_xpath('//a[normalize-space()="Drukuj etykietę"]')).to be_nil
      end

      it 'preselects Etykieta jest for a present label' do
        item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('present'))

        open_book

        expect(selected_state).to eq(%w[present])
      end

      it 'preselects Brak etykiety and offers to print it' do
        item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('needed'))

        open_book

        expect(selected_state).to eq(%w[needed])
        print_link = page.at_xpath('//a[normalize-space()="Drukuj etykietę"]')
        expect(print_link['href']).to eq(admin_inventory_item_label_path(inventory, item.id))
        expect(page.text).to include('320 × 96 px')
      end

      it 'checks the flag box and offers to print the label and the flag' do
        item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('present'), flag_needed: true)

        open_book

        expect(selected_state).to eq(%w[present])
        expect(fieldset.at_css('input[type="checkbox"]')['checked']).to be_present
        expect(page.at_xpath('//a[normalize-space()="Drukuj etykietę i flagę"]')['href'])
          .to eq(admin_inventory_item_label_path(inventory, item.id))
      end

      it 'always links to the label page' do
        open_book

        expect(page.at_xpath('//a[normalize-space()="Etykieta"]')['href'])
          .to eq(admin_inventory_item_label_path(inventory, item.id))
      end

      it 'stores the chosen label state with the check' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, label_status: 'needed', flag_needed: '1' }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
        item.reload
        expect(item).to be_label_needed
        expect(item.flag_needed).to be(true)
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'shows 10 country buttons and an Inny kraj select, all attached to the check form' do
        open_book

        expect(picker.at_css('legend').text).to eq('Kraj do flagi')
        expect(page.at_css('.library-country-list')).to be_nil
        chips = picker.css('label.library-chip')
        expect(chips.size).to eq(10)
        expect(chips.map { |chip| chip.text.strip }).to eq(default_countries)
        inputs = chips.map { |chip| chip.at_css('input') }
        expect(inputs.map { |input| [input['type'], input['name'], input['value']] })
          .to eq(default_countries.map { |name| ['checkbox', 'country[]', name] })
        expect(inputs.map { |input| input['checked'] }.compact).to be_empty

        details = picker.at_css('details.library-other-country')
        expect(details['open']).to be_nil
        expect(details.at_css('summary').text).to eq('Inny kraj')
        select = details.at_css('select[name="country[]"]')
        expect(select['id']).to eq('book-country')
        expect(select['required']).to be_nil
        expect(details.at_css('label[for="book-country"]')).to be_present
        options = select.css('option')
        expect(options.first.text).to eq('Wybierz kraj')
        expect(options.first['value']).to eq('')
        expect(options.drop(1).map { |option| option['value'] }).to eq(Library::Catalog::COUNTRIES - default_countries)

        (inputs + [select]).each do |input|
          expect(input['form']).to eq(form_id)
          expect(input.ancestors('form')).to be_empty
        end
        expect(page.css('select[name="country"]')).to be_empty
        ids = page.css('[id]').map { |node| node['id'] }
        expect(ids).to eq(ids.uniq)
      end

      it 'orders the buttons by use in the catalog, padded with the default countries' do
        create(:library_item, countries: %w[Nepal Peru])
        create(:library_item, countries: %w[Nepal Polska])
        create(:library_item, countries: %w[Nepal Polska Peru])

        open_book

        chips = picker.css('label.library-chip').map { |chip| chip.text.strip }
        expect(chips).to eq(%w[Nepal Polska Peru Słowacja Czechy Austria Niemcy Szwajcaria Włochy Francja])
        expect(picker.css('details select option').map { |option| option['value'] }).to include('Hiszpania', 'Słowenia')
        expect(picker.css('details select option').map { |option| option['value'] }).not_to include('Nepal', 'Polska')
      end

      it 'lists the book countries as a badge and does not offer them again' do
        item.update_columns(countries: %w[Polska Słowacja])

        open_book

        expect(page.at_css('.library-country-list').text).to eq('Kraj: Polska, Słowacja')
        expect(picker.at_css('legend').text).to eq('Dodaj kraj')
        values = picker.css('label.library-chip input').map { |input| input['value'] }
        expect(values).to eq(default_countries - %w[Polska Słowacja])
        select = picker.at_css('select[name="country[]"]')
        expect(select['form']).to eq(form_id)
        expect(select['required']).to be_nil
        expect(select.css('option').map { |option| option['value'] }).not_to include('Polska', 'Słowacja')
        expect(select.css('option').map { |option| option['value'] }.compact_blank)
          .to eq(Library::Catalog::COUNTRIES - default_countries)
      end

      it 'stores the chosen country and the flag request with the check' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, label_status: 'present',
                       flag_needed: '1', country: 'Słowacja' }

        expect(response).to have_http_status(:see_other)
        item.reload
        expect(item.countries).to eq(['Słowacja'])
        expect(item.flag_needed).to be(true)
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'stores several countries sent as country[] with the check' do
        item.update_columns(countries: ['Polska'])

        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, flag_needed: '1',
                       country: ['Słowacja', 'Czechy', ''] }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
        item.reload
        expect(item.countries).to eq(%w[Polska Słowacja Czechy])
        expect(item.flag_needed).to be(true)
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'persists both countries of a check posted with two buttons' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: %w[Austria Niemcy] }

        expect(item.reload.countries).to eq(%w[Austria Niemcy])
      end

      it 'does not require a country on the book screen even when the flag is requested' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, flag_needed: '1', country: [''] }

        expect(response).to have_http_status(:see_other)
        expect(flash[:alert]).to be_nil
        expect(item.reload.flag_needed).to be(true)
        expect(item.countries).to be_empty
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'does not duplicate a country sent again with the check' do
        item.update_columns(countries: ['Polska'])

        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: 'Polska' }
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: 'Czechy' }

        expect(item.reload.countries).to eq(%w[Polska Czechy])
      end

      it 'checks the item without a country when the blank option is left selected' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: '' }

        expect(response).to have_http_status(:see_other)
        expect(item.reload.countries).to be_empty
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'rejects an unknown country without marking the book found' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: 'Atlantyda' }

        expect(flash[:alert]).to eq('Wybierz kraj z listy')
        expect(item.reload.countries).to be_empty
        expect(inventory.checked_items).to be_empty
      end

      it 'rejects an array with an unknown country atomically: no check, no country, no label change' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, label_status: 'needed',
                       flag_needed: '1', country: %w[Polska Atlantyda] }

        expect(flash[:alert]).to eq('Wybierz kraj z listy')
        item.reload
        expect(item.countries).to be_empty
        expect(item.flag_needed).to be(false)
        expect(item).not_to be_label_needed
        expect(inventory.checked_items).to be_empty
      end

      it 'ignores duplicate values in the array' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: %w[Polska Polska Czechy Polska] }

        expect(item.reload.countries).to eq(%w[Polska Czechy])
      end
    end

    it 'does not offer to close the round' do
      open_book

      expect(response.body).not_to include(close_admin_inventory_path(inventory))
    end

    it 'confirms a check with a compact card and an empty focused number field' do
      post admin_inventory_checks_path(inventory), params: { number: item.item_id, selected_item_id: item.id }
      follow_redirect!

      card = page.at_css('.library-success-card')
      expect(card.text).to include('Oznaczono jako znalezioną', '#123 · Tatry zimą')
      expect(card.at_xpath('.//a[normalize-space()="Zdjęcia"]')['href'])
        .to eq(admin_inventory_item_scans_path(inventory, item.id))
      field = page.at_css('input#number')
      expect(field['autofocus']).to be_present
      expect(field['value']).to be_blank
      expect(page.at_css('.library-sticky-bar')).to be_nil
      expect(card.at_xpath('.//a[normalize-space()="Drukuj etykietę"]')).to be_nil
      expect(card.text).not_to include('Etykieta niewydrukowana')
    end

    it 'offers to print the label after a check that left the book without one' do
      post admin_inventory_checks_path(inventory),
           params: { number: item.item_id, selected_item_id: item.id, label_status: 'needed', flag_needed: '0' }
      follow_redirect!

      card = page.at_css('.library-success-card')
      expect(card.text).to include('Etykieta niewydrukowana')
      expect(card.at_xpath('.//a[normalize-space()="Drukuj etykietę"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, item.id))
    end

    it 'offers to print the flag after a check that requested one' do
      post admin_inventory_checks_path(inventory),
           params: { number: item.item_id, selected_item_id: item.id, label_status: 'present', flag_needed: '1' }
      follow_redirect!

      card = page.at_css('.library-success-card')
      expect(card.text).not_to include('Etykieta niewydrukowana')
      expect(card.at_xpath('.//a[normalize-space()="Drukuj etykietę"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, item.id))
    end
  end

  describe 'title search' do
    let(:inventory) { create(:library_inventory) }
    let(:page) { Nokogiri::HTML(response.body) }

    it 'lists matching items as links that preview the selected item' do
      match = create(:library_item, item_id: 321, title: 'Tatry Wysokie')
      create(:library_item, item_id: 322, title: 'Alpy')

      get lookup_admin_inventory_path(inventory), params: { title: 'tatry' }

      expect(response).to have_http_status(:ok)
      links = page.css('a.library-title-result')
      expect(links.map { |link| link['href'] })
        .to eq([lookup_admin_inventory_path(inventory, number: 321, selected_item_id: match.id)])
      expect(links.first.text).to include('#321', 'Tatry Wysokie')
      expect(page.at_css('details[open] input[name="title"]')['value']).to eq('tatry')
      expect(response.body).not_to include('Brak wyników')
      expect(Library::InventoryCheckRecord.count).to eq(0)
    end

    it 'shows an empty state with the new-book link' do
      get lookup_admin_inventory_path(inventory), params: { title: 'Nieistniejąca' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Brak wyników')
      expect(page.css('a.library-title-result')).to be_empty
      expect(page.at_xpath('//a[normalize-space()="Nowa książka"]')['href'])
        .to eq(admin_inventory_path(inventory, new_item: 1))
    end

    it 'asks for at least two characters' do
      get lookup_admin_inventory_path(inventory), params: { title: 'a' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Wpisz co najmniej 2 znaki')
      expect(response.body).not_to include('Brak wyników')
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

    it 'shows the unprinted label note and the print link on the confirmation card' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: 'Nowa książka', doc_type: 'book' } }
      follow_redirect!

      item = Library::ItemRecord.last
      card = Nokogiri::HTML(response.body).at_css('.library-success-card')
      expect(item).to be_label_needed
      expect(card.text).to include('Etykieta niewydrukowana')
      expect(card.at_xpath('.//a[normalize-space()="Drukuj etykietę"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, item.id))
    end
  end

  describe 'report of a round in progress' do
    let(:inventory) { create(:library_inventory) }
    let(:page) { Nokogiri::HTML(response.body) }

    it 'keeps the close action inside a collapsed details with an explanation' do
      get report_admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      details = page.at_css('details')
      expect(details['open']).to be_nil
      expect(details.at_css('summary').text).to eq('Zakończ inwentaryzację')
      expect(details.text).to include('Po zamknięciu nie można już oznaczać książek.')
      form = details.at_css("form[action='#{close_admin_inventory_path(inventory)}']")
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      button = form.at_css('input[type="submit"]')
      expect(button['value']).to eq('Tak, zamknij inwentaryzację')
      expect(button['class']).to include('library-button--danger')
      expect(page.css("form[action='#{close_admin_inventory_path(inventory)}']").size).to eq(1)
    end

    it 'links back to the working screen' do
      get report_admin_inventory_path(inventory)

      expect(page.at_xpath('//a[normalize-space()="Wróć do pracy"]')['href']).to eq(admin_inventory_path(inventory))
    end

    it 'closes the round and redirects to the report' do
      patch close_admin_inventory_path(inventory)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(report_admin_inventory_path(inventory))
      expect(inventory.reload).to be_closed
    end
  end

  describe 'closed round' do
    let(:inventory) { create(:library_inventory, :closed) }

    it 'renders the report page' do
      get report_admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Raport inwentaryzacji')
      expect(response.body).not_to include(close_admin_inventory_path(inventory))
      expect(response.body).not_to include('Wróć do pracy')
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
