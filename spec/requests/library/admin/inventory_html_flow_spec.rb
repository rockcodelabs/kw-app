# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory phone flow', type: :request do
  let(:librarian) { create(:user, :with_library_role) }

  before { sign_in librarian }

  # The text a sighted person reads: no visually hidden text, no collapsed details content, no [hidden] nodes.
  def visible_text(node)
    copy = Nokogiri::HTML(node.to_html).at_css('body')
    copy.css('script, style, noscript, [hidden], .library-visually-hidden').each(&:remove)
    copy.css('details:not([open])').each do |details|
      details.children.reject { |child| child.name == 'summary' }.each(&:remove)
    end
    copy.text.gsub(/\s+/, ' ').strip
  end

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

    it 'keeps the lookup heading and label for screen readers only' do
      inventory = create(:library_inventory)
      get admin_inventory_path(inventory)

      page = Nokogiri::HTML(response.body)
      heading = page.at_css('#lookup-heading')
      expect(heading.text).to eq('Znajdź książkę')
      expect(heading['class']).to include('library-visually-hidden')
      expect(page.at_css('section.library-lookup')['aria-labelledby']).to eq('lookup-heading')
      label = page.at_css('label[for="number"]')
      expect(label.text).to eq('Numer biblioteczny')
      expect(label['class']).to include('library-visually-hidden')
      field = page.at_css('form[method="get"] input#number')
      expect(field['placeholder']).to eq('Numer')
      expect(field['autofocus']).to be_present
      expect(page.at_css('form[method="get"] input[type="submit"][value="Szukaj"]')).to be_present
      expect(visible_text(page.at_css('.library-lookup'))).to eq('')
    end

    it 'has none of the explanatory sentences' do
      get admin_inventory_path(create(:library_inventory))

      expect(response.body).not_to include('Wpisz numer z etykiety', 'Samo wyszukanie nie oznacza', 'Runda w toku',
                                           'Nie masz numeru?')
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
      expect(response.body).not_to include('Sprawdź numer, poszukaj książki po tytule')
      expect(Library::InventoryCheckRecord.count).to eq(0)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css('.library-callout[role="status"]').text.strip).to eq('Nie znaleziono książki o numerze 999')
      details = page.at_css('details[open]')
      expect(details.at_css('summary').text).to eq('Szukaj po tytule')
      form = details.at_css("form[action='#{lookup_admin_inventory_path(inventory)}'][method='get']")
      label = form.at_css('label[for="title"]')
      expect(label.text).to eq('Tytuł lub autor')
      expect(label['class']).to include('library-visually-hidden')
      field = form.at_css('input[type="text"][name="title"]')
      expect(field['inputmode']).to eq('text')
      expect(field['enterkeyhint']).to eq('search')
      expect(field['placeholder']).to eq('Tytuł lub autor')
      expect(visible_text(form.at_css('button[type="submit"]'))).to eq('Szukaj')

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
      expect(response.body).to include('Ten numer ma kilka książek')
      expect(response.body).not_to include('Wybierz książkę, którą masz w ręce')
      expect(Nokogiri::HTML(response.body).css('a.library-candidate').map { |link| link.text.strip })
        .to eq(["Pierwszy kandydat · rekord #{first.id}", "Drugi kandydat · rekord #{second.id}"])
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

    it 'has no print queue badge, only the report link' do
      create(:library_item)

      get admin_inventory_path(inventory)

      expect(page.at_xpath('//a[starts-with(normalize-space(), "Do wydruku")]')).to be_nil
      expect(page.at_css('.library-round-header .library-badge').text).to eq('Dziś: 0')
      expect(page.at_xpath('//a[normalize-space()="Raport"]')['href']).to eq(report_admin_inventory_path(inventory))
    end

    it 'lists only the last three checks' do
      4.times do |index|
        create(:library_inventory_check, inventory: inventory, checked_at: (index + 1).minutes.ago)
      end

      get admin_inventory_path(inventory)

      expect(page.css('details.library-recent-checks li').size).to eq(3)
    end

    it 'collapses the recent checks into a details without the open attribute' do
      create_list(:library_inventory_check, 2, inventory: inventory)

      get admin_inventory_path(inventory)

      details = page.at_css('details.library-recent-checks')
      expect(details).to be_present
      expect(details['class'].split).to include('library-details')
      expect(details.has_attribute?('open')).to be(false)
      expect(details.at_css('summary').text).to eq('Ostatnio znalezione (2)')
      expect(visible_text(page.at_css('main, body'))).not_to include('Library item')
    end

    it 'renders no recent checks block when nothing was found yet' do
      get admin_inventory_path(inventory)

      expect(page.at_css('details.library-recent-checks')).to be_nil
      expect(response.body).not_to include('Ostatnio znalezione')
    end

    it 'offers a collapsed title search and the new-book link when no lookup was made' do
      get admin_inventory_path(inventory)

      details = page.at_css('details')
      expect(details['open']).to be_nil
      expect(details.at_css('summary').text).to eq('Szukaj po tytule')
      expect(page.css('details').size).to eq(1)
      expect(details.at_css('input[name="title"]')).to be_present
      expect(page.at_xpath('//a[normalize-space()="Nowa książka"]')['href'])
        .to eq(admin_inventory_path(inventory, new_item: 1))
      expect(response.body).not_to include('Dodaj książkę bez etykiety', 'Nie masz numeru?')
      expect(page.at_css('.library-sticky-bar')).to be_nil
    end

    it 'shows the new-book form after the new-book link' do
      get admin_inventory_path(inventory, new_item: 1)

      expect(response.body).to include('Dodaj nową książkę')
    end

    it 'keeps the new-book form free of explanatory paragraphs' do
      get admin_inventory_path(inventory, new_item: 1)

      form_card = page.at_css('section[aria-labelledby="new-item-heading"]')
      expect(response.body).not_to include('Numer zostanie przydzielony automatycznie')
      expect(form_card.css('p.library-muted')).to be_empty
      expect(form_card.css('.library-field').first.at_css('input[name="item[title]"]')).to be_present
      expect(form_card.at_css('select[name="item[doc_type]"]')).to be_present
      expect(form_card.at_css('input[type="submit"]')['value']).to eq('Dodaj i oznacz jako znalezioną')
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

    it 'shows the compact book card with the title only for a plain book on the shelf' do
      open_book

      card = page.at_css('.library-book-card')
      expect(card.at_css('h2').text).to eq('Tatry zimą')
      expect(card.css('.library-badge')).to be_empty
      expect(card.text).not_to include('Numer 123', 'Na miejscu', 'Książka', 'Zdjęcia:')
      expect(page.at_css('.library-label-block__value').text).to eq('#123')
    end

    it 'shows the authors, publisher and year line under the title' do
      item.update!(publisher: 'Sklepik', publishment_at: Date.new(1999, 5, 1))

      open_book

      expect(page.at_css('.library-book-card__details').text).to eq('Sklepik · 1999')
    end

    it 'shows badges only for non-default states' do
      item.update!(doc_type: 'guide', reading_room: true)
      create(:library_item_reservation, item: item)

      open_book

      badges = page.css('.library-book-card .library-badge')
      expect(badges.map(&:text)).to eq(%w[Przewodnik Wypożyczona Czytelnia])
      expect(badges.map { |badge| badge['class'] }[1]).to include('library-badge--warning')
    end

    it 'labels a magazine and never shows a Książka type badge' do
      item.update!(doc_type: 'magazine')

      open_book

      expect(page.css('.library-book-card .library-badge').map(&:text)).to eq(%w[Czasopismo])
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
      { cover_tile => ['cover', 'Okładka'], contents_tile => ['contents', 'Spis treści'] }.each do |tile, (kind, title)|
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
        label = form.at_css("label[for='#{file['id']}']")
        expect(label.at_css('.library-photo-tile__icon')['aria-hidden']).to eq('true')
        expect(label.at_css('.library-photo-tile__action').text).to eq('Dodaj')
        expect(visible_text(label)).to eq('📷Dodaj')
        expect(label.at_css('.library-visually-hidden').text).to eq(" - #{title}")
        expect(form.at_css('noscript').to_html).to include('Zapisz zdjęcie')
      end
    end

    it 'keeps the photos card title for screen readers only and the tile titles visible' do
      open_book

      heading = page.at_css('#book-photos-heading')
      expect(heading.text).to eq('Zdjęcia')
      expect(heading['class']).to include('library-visually-hidden')
      expect(cover_tile.at_css('h3')['class']).not_to include('library-visually-hidden')
      expect(contents_tile.at_css('h3')['class']).not_to include('library-visually-hidden')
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
      expect(form.at_css('label .library-photo-tile__action').text).to eq('Zmień')
      expect(form.at_css('label .library-visually-hidden').text).to eq(' - Okładka')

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

        expect(visible_text(more.at_css('summary'))).to eq('Więcej')
        expect(more.at_css('summary').text).to eq('Więcej zdjęć (opcjonalnie)')
        expect(more.has_attribute?('open')).to be(false)
        expect(more.css('.library-extra-scan')).to be_empty
        expect(page.css('section.library-photo-tile').size).to eq(4)
      end

      it 'is collapsed with no photos at all and has no counter paragraph' do
        open_book

        expect(more.has_attribute?('open')).to be(false)
        expect(more.at_css('.library-more-photos__counter')).to be_nil
        expect(more.text).not_to include('Zdjęcia: ')
        expect(page.at_xpath('//a[normalize-space()="Wszystkie zdjęcia (0/5)"]')).to be_present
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
          expect(form.at_css("label[for='#{file['id']}'] .library-photo-tile__action").text).to eq('Dodaj')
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
        expect(add_tiles.size).to eq(2)
      end

      it 'keeps the add tiles while below the limit' do
        create(:library_scan, kind: :map, item: item)

        open_book

        expect(more.has_attribute?('open')).to be(true)
        expect(add_tiles.size).to eq(2)
        expect(more.text).not_to include(limit_text)
      end

      it 'hides the add tiles and shows the limit text at five scans' do
        create(:library_scan, :cover, item: item)
        create(:library_scan, kind: :contents, item: item)
        create_list(:library_scan, 3, kind: :other, item: item)

        open_book

        expect(more.has_attribute?('open')).to be(true)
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

    describe 'sticky check form' do
      it 'carries only the number and the selected item, no label or country fields' do
        open_book

        form = page.at_css('.library-sticky-bar form')
        expect(form['action']).to eq(admin_inventory_checks_path(inventory))
        expect(form['method']).to eq('post')
        expect(form.css('input[type="hidden"]').map { |input| [input['name'], input['value']] }.reject { |name, _| name == 'authenticity_token' })
          .to eq([['number', '123'], ['selected_item_id', item.id.to_s]])
        expect(form.at_css('button[type="submit"]').text).to include('Zgadza się', 'Oznacz jako znalezioną')
        expect(page.css('[form]')).to be_empty
        expect(page.css('input[name="label_status"], input[name="flag_needed"]')).to be_empty
      end

      it 'checks the book without touching its countries' do
        item.update_columns(countries: ['Polska'])

        post admin_inventory_checks_path(inventory), params: { number: item.item_id, selected_item_id: item.id }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(admin_inventory_path(inventory, checked_item_id: item.id))
        expect(item.reload.countries).to eq(['Polska'])
        expect(inventory.checked_items).to contain_exactly(item)
      end

      it 'ignores country and label params of old forms' do
        post admin_inventory_checks_path(inventory),
             params: { number: item.item_id, selected_item_id: item.id, country: 'Atlantyda', label_status: 'needed' }

        expect(response).to have_http_status(:see_other)
        expect(flash[:alert]).to be_nil
        expect(item.reload.countries).to be_empty
        expect(inventory.checked_items).to contain_exactly(item)
      end
    end

    it 'does not offer to close the round' do
      open_book

      expect(response.body).not_to include(close_admin_inventory_path(inventory))
    end

    it 'confirms a check with one short line and an empty focused number field' do
      post admin_inventory_checks_path(inventory), params: { number: item.item_id, selected_item_id: item.id }
      follow_redirect!

      card = page.at_css('.library-success-card')
      expect(card['role']).to eq('status')
      expect(visible_text(card)).to eq('✓ #123 · Tatry zimą')
      heading = card.at_css('h2')
      expect(heading.text).to eq('Oznaczono jako znalezioną')
      expect(heading['class']).to include('library-visually-hidden')
      expect(card.at_xpath('.//a')).to be_nil
      expect(card.text).not_to include('Zdjęcia')
      field = page.at_css('input#number')
      expect(field['autofocus']).to be_present
      expect(field['value']).to be_blank
      expect(page.at_css('.library-sticky-bar')).to be_nil
      expect(card.at_xpath('.//a[normalize-space()="Drukuj etykietę"]')).to be_nil
      expect(card.text).not_to include('Etykieta niewydrukowana')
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

    it 'creates, checks, and redirects 303 to the book screen of the new item' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: 'Nowa książka', doc_type: 'book' } }

      item = Library::ItemRecord.last
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id))
      expect(flash[:notice]).to eq('Dodano i oznaczono nową książkę')
      expect(inventory.checked_items).to contain_exactly(item)
    end

    it 'shows the print buttons of the new book right after adding it' do
      post create_item_admin_inventory_checks_path(inventory),
           params: { item: { title: 'Nowa książka', doc_type: 'book' } }
      follow_redirect!

      item = Library::ItemRecord.last
      page = Nokogiri::HTML(response.body)
      expect(response.body).to include('Dodano i oznaczono nową książkę')
      expect(page.at_css('.library-book-card').text).to include('Nowa książka')
      expect(page.at_css('.library-label-block__value').text).to eq("##{item.item_id}")
      expect(page.at_xpath('//button[normalize-space()="Drukuj numer"]')).to be_present
      expect(page.at_css('.library-success-card')).to be_nil
      expect(response.body).not_to include('Etykieta niewydrukowana')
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
