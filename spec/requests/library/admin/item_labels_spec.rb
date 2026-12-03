# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library item labels', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:item) { create(:library_item, item_id: 123, title: 'Tatry zimą', label_status: :needed) }
  let(:label_path) { admin_inventory_item_label_path(inventory, item.id) }
  let(:page) { Nokogiri::HTML(response.body) }

  def link(text)
    page.at_xpath("//a[normalize-space()='#{text}']")
  end

  def button(text)
    page.at_xpath("//button[normalize-space()='#{text}']")
  end

  def print_scripts
    page.css('script[src]').select do |node|
      node['src'].include?('niimbluelib') || node['src'].include?('library_label_print')
    end
  end

  describe 'authorization' do
    before { sign_in create(:user) }

    it 'refuses the label image to a user without the library role' do
      sign_out librarian
      sign_in create(:user)

      get admin_inventory_item_label_path(inventory, item.id, format: :png)

      expect(response).to have_http_status(:forbidden)
    end

    it 'redirects a user without the library role away from the label page' do
      get label_path
      expect(response).to redirect_to(root_path)

      patch label_path, params: { printed: 'label' }
      expect(response).to redirect_to(root_path)
      expect(item.reload.label_printed_at).to be_nil
    end

    it 'redirects the print list for a user without the library role' do
      get labels_admin_inventory_path(inventory)

      expect(response).to redirect_to(root_path)
    end
  end

  describe 'GET label page' do
    before { sign_in librarian }

    it 'renders the title, the PNG preview and the share actions for a round in progress' do
      get label_path

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text).to eq('Etykieta #123')
      expect(response.body).to include('Tatry zimą')

      png_path = admin_inventory_item_label_path(inventory, item.id, format: :png)
      image = page.at_css('img.library-label-preview__image')
      expect(image['src']).to eq(png_path)
      expect(image['alt']).to be_present
      expect(image['width']).to eq('320')
      expect(image['height']).to eq('96')
      expect(page.at_css('figcaption').text).to include('Rozmiar 12 × 40 mm', 'NIIMBOT', 'Bluefy')

      download = link('Pobierz PNG')
      expect(download['href']).to eq(png_path)
      expect(download['download']).to eq('etykieta-123.png')
      open_image = link('Otwórz obraz')
      expect(open_image['href']).to eq(png_path)
      expect(open_image['target']).to eq('_blank')
    end

    it 'talks about no barcode, Code 128 or flag pictures, with or without a country' do
      [[], %w[Polska Słowacja]].each do |countries|
        item.update_columns(countries: countries, flag_needed: true)

        get label_path

        text = [response.body, *page.css('img').map { |img| img['alt'] }].join(' ')
        expect(text).not_to match(/code ?128|barcode|kod(em)? kreskow|rastr|czarno-bia/i)
        expect(page.at_css('img.library-label-preview__image')['alt']).to eq('Podgląd etykiety z numerem 123')
      end
    end

    it 'links back to the book on the working screen for a round in progress' do
      get label_path

      expect(link('Wróć do książki')['href'])
        .to eq(lookup_admin_inventory_path(inventory, number: 123, selected_item_id: item.id))
    end

    it 'renders for a closed round and links back to the print list' do
      closed = create(:library_inventory, :closed)

      get admin_inventory_item_label_path(closed, item.id)

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text).to eq('Etykieta #123')
      expect(link('Wróć do listy do wydruku')['href']).to eq(labels_admin_inventory_path(closed))
      expect(link('Wróć do książki')).to be_nil
    end

    it 'shows the current state of a book that needs a label and a flag' do
      item.update_columns(flag_needed: true)

      get label_path

      list = page.at_css('.library-label-state').text
      expect(list).to include('Stan: Brak etykiety, do wydruku', 'Flaga do wydruku: tak', 'Ostatni wydruk: brak')
    end

    it 'shows the last print date' do
      item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('present'),
                          label_printed_at: Time.zone.local(2026, 12, 3, 14, 5))

      get label_path

      list = page.at_css('.library-label-state').text
      expect(list).to include('Stan: Etykieta jest', 'Flaga do wydruku: nie', 'Ostatni wydruk: 03.12.2026 14:05')
    end

    it 'offers the label and flag print buttons as PATCH forms back to the book' do
      item.update_columns(flag_needed: true, countries: ['Polska'])

      get label_path

      %w[label flag].zip(['Wydrukowano etykietę', 'Wydrukowano flagę']).each do |printed, text|
        form = button(text).ancestors('form').first
        expect(form['action']).to eq(label_path)
        expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
        expect(form.at_css('input[name="printed"]')['value']).to eq(printed)
        expect(form.at_css('input[name="return_to"]')['value']).to eq('book')
      end
    end

    it 'does not offer to mark a flag printed while the book has no country' do
      item.update_columns(flag_needed: true, countries: [])

      get label_path

      expect(button('Wydrukowano flagę')).to be_nil
      expect(page.text).to include('Książka nie ma kraju')
    end

    it 'hides the label print button once printed and the flag button without a flag request' do
      item.update_columns(label_status: Library::ItemRecord.label_statuses.fetch('present'),
                          label_printed_at: Time.current)

      get label_path

      expect(button('Wydrukowano etykietę')).to be_nil
      expect(button('Wydrukowano flagę')).to be_nil
    end

    it 'offers a state form with the current selection' do
      item.update_columns(flag_needed: true)

      get label_path

      form = button('Zapisz stan etykiety').ancestors('form').first
      expect(form['action']).to eq(label_path)
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="return_to"]')['value']).to eq('book')
      expect(form.at_css('input[name="label_status"][value="needed"]')['checked']).to be_present
      expect(form.at_css('input[name="label_status"][value="present"]')['checked']).to be_nil
      expect(form.at_css('input[type="hidden"][name="flag_needed"]')['value']).to eq('0')
      expect(form.at_css('input[type="checkbox"][name="flag_needed"]')['checked']).to be_present
    end

    it 'has unique element ids' do
      get label_path

      ids = page.css('[id]').map { |node| node['id'] }
      expect(ids).to eq(ids.uniq)
    end

    it 'does not render a preview for a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id)

      expect(response).to have_http_status(:ok)
      expect(page.at_css('img.library-label-preview__image')).to be_nil
      expect(response.body).to include('nie ma numeru bibliotecznego')
    end
  end

  describe 'GET label PNG' do
    before { sign_in librarian }

    it 'serves a 320x96 PNG inline' do
      get admin_inventory_item_label_path(inventory, item.id, format: :png)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/png')
      expect(response.headers['Content-Disposition']).to start_with('inline')
      body = response.body.b
      expect(body.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
      expect(body.byteslice(16, 8).unpack('NN')).to eq([320, 96])
    end

    it 'returns 404 for a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id, format: :png)

      expect(response).to have_http_status(:not_found)
    end

    it 'serves a 320x96 flag PNG for a catalog country' do
      get admin_inventory_item_label_path(inventory, item.id, format: :png, country: 'Słowacja')

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/png')
      expect(response.headers['Content-Disposition']).to start_with('inline')
      expect(response.headers['Content-Disposition']).to include('flaga-sk.png')
      body = response.body.b
      expect(body.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
      expect(body.byteslice(16, 8).unpack('NN')).to eq([320, 96])
      image = MiniMagick::Image.read(body)
      expect([image.width, image.height]).to eq([320, 96])
    end

    it 'does not depend on the book countries for the flag image' do
      expect(item.countries).to be_empty

      get admin_inventory_item_label_path(inventory, item.id, format: :png, country: 'Polska')

      expect(response).to have_http_status(:ok)
    end

    it 'returns 404 for a country without a flag' do
      get admin_inventory_item_label_path(inventory, item.id, format: :png, country: 'Atlantyda')

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 for a flag of a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id, format: :png, country: 'Polska')

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses the flag image to a user without the library role' do
      sign_out librarian
      sign_in create(:user)

      get admin_inventory_item_label_path(inventory, item.id, format: :png, country: 'Polska')

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'flag section on the label page' do
    before { sign_in librarian }

    def flag_png_path(country)
      admin_inventory_item_label_path(inventory, item.id, format: :png, country: country)
    end

    let(:flag_section) { page.at_css('section[aria-labelledby="label-flag-heading"]') }
    let(:default_countries) { Library::ItemRecord::DEFAULT_FREQUENT_COUNTRIES }

    it 'shows a flag card with preview, download and open links for every country of the book' do
      item.update_columns(countries: %w[Polska Słowacja])

      get label_path

      expect(flag_section.at_css('h2').text).to eq('Flaga kraju')
      expect(flag_section.text).not_to include('czarno-biała', 'rastrowana')
      cards = flag_section.css('article.library-flag-card')
      expect(cards.map { |card| card.at_css('h3').text }).to eq(['Flaga: Polska (PL)', 'Flaga: Słowacja (SK)'])
      { 'Polska' => 'pl', 'Słowacja' => 'sk' }.each_with_index do |(country, code), index|
        card = cards[index]
        image = card.at_css('img.library-flag-preview__image')
        expect(image['src']).to eq(flag_png_path(country))
        expect(image['src']).to include('.png', "country=#{CGI.escape(country)}")
        expect(image['alt']).to eq("Flaga: #{country} (#{code.upcase})")
        expect([image['width'], image['height']]).to eq(%w[320 96])
        download = card.at_css('a[download]')
        expect(download.text).to eq('Pobierz PNG')
        expect(download['href']).to eq(flag_png_path(country))
        expect(download['download']).to eq("flaga-#{code}.png")
        open_image = card.at_xpath('.//a[normalize-space()="Otwórz obraz"]')
        expect(open_image['href']).to eq(flag_png_path(country))
        expect(open_image['target']).to eq('_blank')
      end
      expect(flag_section.at_css('.library-callout')).to be_nil
      expect(flag_section.at_css('select, input[name="country[]"]')).to be_nil
    end

    it 'skips a country that has no flag' do
      item.update_columns(countries: %w[Atlantyda Polska])

      get label_path

      expect(flag_section.css('article.library-flag-card').map { |card| card.at_css('h3').text }).to eq(['Flaga: Polska (PL)'])
      expect(flag_section.text).not_to include('Atlantyda')
      expect(page.css('img[src*="Atlantyda"]')).to be_empty
    end

    it 'asks for a country when the book has none and offers country buttons in a form that requires a choice' do
      get label_path

      expect(flag_section.css('article.library-flag-card')).to be_empty
      expect(flag_section.at_css('.library-callout').text).to include('Książka nie ma kraju. Wybierz kraj, aby przygotować flagę.')
      form = flag_section.at_xpath('.//button[normalize-space()="Zapisz kraj i przygotuj flagę"]').ancestors('form').first
      expect(form['action']).to eq(label_path)
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="flag_needed"]')['value']).to eq('1')
      expect(form.at_css('input[name="require_country"]')['value']).to eq('1')
      expect(form.at_css('input[name="return_to"]')['value']).to eq('book')

      chips = form.css('label.library-chip')
      expect(chips.map { |chip| chip.text.strip }).to eq(default_countries)
      expect(chips.map { |chip| chip.at_css('input')['type'] }.uniq).to eq(['checkbox'])
      expect(chips.map { |chip| chip.at_css('input')['name'] }.uniq).to eq(['country[]'])
      expect(chips.map { |chip| chip.at_css('input')['form'] }.uniq).to eq([nil])
      expect(form.at_css('details summary').text).to eq('Inny kraj')
      select = form.at_css('details select[name="country[]"]')
      expect(select['form']).to be_nil
      options = select.css('option')
      expect(options.first.text).to eq('Wybierz kraj')
      expect(options.first['value']).to eq('')
      expect(options.drop(1).map { |option| option['value'] }).to eq(Library::Catalog::COUNTRIES - default_countries)
      expect(page.css('select').size).to eq(1)
      expect(page.css('input[name="country[]"]').size).to eq(10)
    end

    it 'orders the country buttons by how often the countries are used' do
      create(:library_item, countries: %w[Nepal Polska])
      create(:library_item, countries: %w[Nepal])

      get label_path

      chips = flag_section.css('form label.library-chip').map { |chip| chip.text.strip }
      expect(chips).to eq(Library::ItemRecord.frequent_countries)
      expect(chips.first(2)).to eq(%w[Nepal Polska])
      expect(chips.size).to eq(10)
      expect(flag_section.css('details select option').map { |option| option['value'] }).not_to include('Nepal')
    end

    it 'shows the flag print form only while a flag is requested' do
      item.update_columns(countries: ['Polska'])

      get label_path
      expect(button('Wydrukowano flagę')).to be_nil

      item.update_columns(flag_needed: true)
      get label_path
      fresh_page = Nokogiri::HTML(response.body)
      form = fresh_page.at_xpath("//button[normalize-space()='Wydrukowano flagę']").ancestors('form').first
      expect(form.at_css('input[name="printed"]')['value']).to eq('flag')
      expect(form.at_css('input[name="flag_needed"]')['value']).to eq('1')
    end

    it 'lets the librarian add one more country in the state form with the book country not offered again' do
      item.update_columns(countries: ['Polska'])

      get label_path

      state_form = button('Zapisz stan etykiety').ancestors('form').first
      expect(state_form.at_css('.library-country-list').text).to eq('Kraj: Polska')
      expect(state_form.at_css('.library-country-picker legend').text).to eq('Dodaj kraj')
      chips = state_form.css('label.library-chip input[name="country[]"]')
      expect(chips.size).to eq(9)
      expect(chips.map { |input| input['value'] }).not_to include('Polska')
      expect(state_form.css('select[name="country[]"] option').map { |option| option['value'] }).not_to include('Polska')
      expect(state_form.at_css('select[name="country[]"]')['required']).to be_nil
      expect(state_form.at_css('label.library-checkbox').text.strip).to eq('Dodatkowo: flaga kraju do wydruku')
      expect(state_form.text).to include('Na fladze drukuje się kod kraju, np. PL.')
    end

    it 'saves several countries chosen with buttons in one go' do
      patch label_path, params: { country: %w[Słowacja Czechy], flag_needed: '1', require_country: '1', return_to: 'book' }

      item.reload
      expect(item.countries).to eq(%w[Słowacja Czechy])
      expect(item.flag_needed).to be(true)
    end

    it 'requires a choice in the no-country form: nothing chosen means an alert and no change' do
      patch label_path, params: { country: [''], flag_needed: '1', require_country: '1', return_to: 'book' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(lookup_admin_inventory_path(inventory, number: 123, selected_item_id: item.id))
      expect(flash[:alert]).to eq('Wybierz kraj, aby przygotować flagę')
      item.reload
      expect(item.countries).to be_empty
      expect(item.flag_needed).to be(false)
    end

    it 'accepts the no-country form when only the Inny kraj select was used' do
      patch label_path, params: { country: ['', 'Nepal'], flag_needed: '1', require_country: '1' }

      expect(flash[:alert]).to be_nil
      expect(item.reload.countries).to eq(['Nepal'])
    end

    it 'does not require a country for the state form that leaves the flag as it is' do
      item.update_columns(flag_needed: true)

      patch label_path, params: { label_status: 'present', flag_needed: '1', country: [''] }

      expect(flash[:alert]).to be_nil
      expect(item.reload).to be_label_present
      expect(item.flag_needed).to be(true)
    end

    it 'saves a country with the flag request from the no-country form' do
      patch label_path, params: { country: 'Słowacja', flag_needed: '1', return_to: 'book' }

      item.reload
      expect(item.countries).to eq(['Słowacja'])
      expect(item.flag_needed).to be(true)
    end

    it 'adds a country without duplicating an existing one' do
      item.update_columns(countries: ['Polska'])

      patch label_path, params: { country: 'Słowacja', flag_needed: '1' }
      patch label_path, params: { country: 'Słowacja' }
      patch label_path, params: { country: 'Polska' }

      expect(item.reload.countries).to eq(%w[Polska Słowacja])
    end

    it 'rejects an unknown country, changing nothing' do
      patch label_path, params: { country: 'Atlantyda', flag_needed: '1' }

      expect(response).to have_http_status(:see_other)
      expect(flash[:alert]).to eq('Wybierz kraj z listy')
      item.reload
      expect(item.countries).to be_empty
      expect(item.flag_needed).to be(false)
    end

    it 'rejects an array with one unknown country atomically' do
      patch label_path, params: { country: %w[Polska Atlantyda], flag_needed: '1', label_status: 'present' }

      expect(flash[:alert]).to be_present
      item.reload
      expect(item.countries).to be_empty
      expect(item.flag_needed).to be(false)
      expect(item).to be_label_needed
    end

    it 'ignores duplicate values in an array' do
      patch label_path, params: { country: %w[Polska Polska Słowacja Polska] }

      expect(item.reload.countries).to eq(%w[Polska Słowacja])
    end

    it 'has unique element ids with and without countries' do
      get label_path
      ids = page.css('[id]').map { |node| node['id'] }
      expect(ids).to eq(ids.uniq)

      item.update_columns(countries: %w[Polska Słowacja], flag_needed: true)
      get label_path
      ids = Nokogiri::HTML(response.body).css('[id]').map { |node| node['id'] }
      expect(ids).to include('label-page-country', 'label-page-country-0')
      expect(ids).to eq(ids.uniq)
    end
  end

  describe 'direct printing on the label page' do
    before { sign_in librarian }

    let(:png_path) { admin_inventory_item_label_path(inventory, item.id, format: :png) }

    def flag_png_path(country)
      admin_inventory_item_label_path(inventory, item.id, format: :png, country: country)
    end

    def flag_mark
      { 'url' => label_path, 'params' => { 'printed' => 'flag', 'return_to' => 'book' } }
    end

    def flag_cards
      page.css('article.library-flag-card')
    end

    it 'renders one printer container with status, hidden unsupported hint and flip checkbox' do
      get label_path

      containers = page.css('[data-label-printer]')
      expect(containers.size).to eq(1)
      container = containers.first
      expect(container.at_css('h2#label-printer-heading').text).to eq('Drukuj na drukarce')
      status = container.at_css('p[data-printer-status][role="status"][aria-live="polite"]')
      expect(status.text.strip).to eq('')
      unsupported = container.at_css('p[data-printer-unsupported][hidden]')
      expect(unsupported.text.strip).to eq(
        'Ta przeglądarka nie obsługuje Bluetooth. Na iPhonie otwórz tę stronę w przeglądarce Bluefy ' \
        '(w Safari druk bezpośredni nie działa). Możesz też pobrać PNG i wydrukować z aplikacji NIIMBOT.'
      )
      flip = container.at_css('label > input[type="checkbox"][data-printer-flip]')
      expect(flip.parent.text.strip).to eq('Odwróć kierunek wydruku (jeśli etykieta wychodzi do góry nogami)')
      expect(container.text).to include('Pierwsze drukowanie: włącz drukarkę, zamknij aplikację NIIMBOT ' \
                                        'i wybierz drukarkę z listy.')
    end

    it 'puts the printer card above the PNG download card and keeps the fallback links' do
      get label_path

      headings = page.css('section.library-card h1, section.library-card h2').map(&:text)
      expect(headings.index('Drukuj na drukarce')).to be < headings.index('Obraz etykiety')
      expect(link('Pobierz PNG')['href']).to eq(png_path)
      expect(button('Wydrukowano etykietę')).to be_present
    end

    it 'loads the NIIMBOT library before the print script, both deferred' do
      get label_path

      scripts = print_scripts
      expect(scripts.size).to eq(2)
      expect(scripts.first['src']).to eq('/vendor/niimbluelib-0.49.1.min.js')
      expect(scripts.last['src']).to include('library_label_print')
      expect(scripts.map { |node| node.attributes.key?('defer') }).to eq([true, true])
    end

    it 'offers a large print button with a label job that marks the label printed' do
      get label_path

      node = button('Drukuj etykietę')
      expect(node['type']).to eq('button')
      expect(node['class'].split).to include('library-button--primary-large')
      job = JSON.parse(node['data-print-job'])
      expect(job['png']).to eq(png_path)
      expect(job['png']).to end_with('/label.png')
      expect(job['title']).to eq('#123 Tatry zimą')
      expect(job['mark']['url']).to eq(label_path)
      expect(job['mark']['params']).to eq('printed' => 'label', 'return_to' => 'book')
    end

    it 'has no label print button for a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id)

      expect(button('Drukuj etykietę')).to be_nil
      expect(page.css('[data-print-job], [data-print-all]')).to be_empty
      expect(page.css('[data-label-printer] [data-printer-status]')).to be_empty
    end

    it 'gives a single-country flag job a flag mark when the flag is requested' do
      item.update_columns(flag_needed: true, countries: ['Polska'])

      get label_path

      node = flag_cards.first.at_xpath('.//button[normalize-space()="Drukuj flagę"]')
      expect(node['type']).to eq('button')
      job = JSON.parse(node['data-print-job'])
      expect(job['png']).to eq(flag_png_path('Polska'))
      expect(job['title']).to eq('Flaga: PL')
      expect(job['mark']).to eq(flag_mark)
      expect(page.css('[data-print-all]')).to be_empty
    end

    it 'gives a single-country flag job no mark when no flag is requested' do
      item.update_columns(flag_needed: false, countries: ['Polska'])

      get label_path

      job = JSON.parse(flag_cards.first.at_xpath('.//button[normalize-space()="Drukuj flagę"]')['data-print-job'])
      expect(job['png']).to eq(flag_png_path('Polska'))
      expect(job['mark']).to be_nil
    end

    it 'gives two flag jobs no marks and a batch button marking only the last one' do
      item.update_columns(flag_needed: true, countries: %w[Polska Słowacja])

      get label_path

      singles = flag_cards.map do |card|
        JSON.parse(card.at_xpath('.//button[normalize-space()="Drukuj flagę"]')['data-print-job'])
      end
      expect(singles.map { |job| job['title'] }).to eq(['Flaga: PL', 'Flaga: SK'])
      expect(singles.map { |job| job['png'] }).to eq([flag_png_path('Polska'), flag_png_path('Słowacja')])
      expect(singles.map { |job| job['mark'] }).to eq([nil, nil])

      batch = button('Drukuj wszystkie flagi (2)')
      expect(batch['type']).to eq('button')
      expect(batch.attributes.key?('data-print-all')).to be(true)
      jobs = JSON.parse(batch['data-jobs'])
      expect(jobs.map { |job| job['title'] }).to eq(['Flaga: PL', 'Flaga: SK'])
      expect(jobs.map { |job| job['mark'] }).to eq([nil, flag_mark])
    end

    it 'leaves the batch flag jobs unmarked when no flag is requested' do
      item.update_columns(flag_needed: false, countries: %w[Polska Słowacja])

      get label_path

      expect(JSON.parse(button('Drukuj wszystkie flagi (2)')['data-jobs']).map { |job| job['mark'] }).to eq([nil, nil])
    end

    it 'counts only countries with a flag and has no batch button for one' do
      item.update_columns(flag_needed: true, countries: %w[Atlantyda Polska])

      get label_path

      expect(page.css('[data-print-all]')).to be_empty
      expect(flag_cards.size).to eq(1)
      expect(JSON.parse(flag_cards.first.at_css('[data-print-job]')['data-print-job'])['mark']).to eq(flag_mark)
    end

    it 'has no flag print button for a country-less book' do
      get label_path

      expect(page.css('article.library-flag-card')).to be_empty
      expect(page.css('[data-print-job]').size).to eq(1)
    end

    it 'has unique element ids with the printer card' do
      item.update_columns(flag_needed: true, countries: %w[Polska Słowacja])

      get label_path

      ids = page.css('[id]').map { |node| node['id'] }
      expect(ids).to eq(ids.uniq)
    end
  end

  describe 'PATCH label' do
    before { sign_in librarian }

    it 'marks the label printed: sets the date and the present state' do
      patch label_path, params: { printed: 'label', return_to: 'book' }

      item.reload
      expect(item).to be_label_present
      expect(item.label_printed_at).to be_within(1.minute).of(Time.current)
      expect(response).to have_http_status(:see_other)
      expect(flash[:notice]).to eq('Zapisano: etykieta wydrukowana')
    end

    it 'marks the flag printed without touching the label state' do
      item.update_columns(flag_needed: true)

      patch label_path, params: { printed: 'flag', return_to: 'book' }

      item.reload
      expect(item.flag_needed).to be(false)
      expect(item).to be_label_needed
      expect(item.label_printed_at).to be_nil
      expect(flash[:notice]).to eq('Zapisano: flaga wydrukowana')
    end

    it 'saves the label state and the flag request' do
      patch label_path, params: { label_status: 'present', flag_needed: '1' }

      item.reload
      expect(item).to be_label_present
      expect(item.flag_needed).to be(true)
      expect(flash[:notice]).to eq('Zapisano stan etykiety')
    end

    it 'rejects an invalid label state with a 303 and an alert, changing nothing' do
      patch label_path, params: { label_status: 'bogus', flag_needed: '1', return_to: 'book' }

      expect(response).to have_http_status(:see_other)
      expect(flash[:alert]).to be_present
      item.reload
      expect(item).to be_label_needed
      expect(item.flag_needed).to be(false)
    end

    it 'redirects to the book for return_to=book while the round is in progress' do
      patch label_path, params: { printed: 'label', return_to: 'book' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(lookup_admin_inventory_path(inventory, number: 123, selected_item_id: item.id))
    end

    it 'redirects to the label page for return_to=book when the round is closed' do
      closed = create(:library_inventory, :closed)

      patch admin_inventory_item_label_path(closed, item.id), params: { printed: 'label', return_to: 'book' }

      expect(response).to redirect_to(admin_inventory_item_label_path(closed, item.id))
    end

    it 'redirects to the print list for return_to=list' do
      patch label_path, params: { printed: 'label', return_to: 'list' }

      expect(response).to redirect_to(labels_admin_inventory_path(inventory))
    end
  end

  describe 'GET print list' do
    before { sign_in librarian }

    let(:cards) { page.css('article.library-label-item') }

    it 'lists only books awaiting print in number order' do
      create(:library_item, item_id: 30, title: 'Trzydziesta', label_status: :needed)
      create(:library_item, item_id: 10, title: 'Dziesiąta', label_status: :present, flag_needed: true)
      create(:library_item, item_id: 20, title: 'Dwudziesta', label_status: :needed)
      create(:library_item, item_id: 5, title: 'Gotowa', label_status: :present)
      create(:library_item, item_id: 6, title: 'Nieznana', label_status: :unknown)

      get labels_admin_inventory_path(inventory)

      expect(response).to have_http_status(:ok)
      expect(page.at_css('h1').text).to eq('Do wydruku')
      expect(page.at_css('.library-page-header').text).to include('Liczba książek: 3')
      expect(cards.map { |card| card.at_css('h2').text }).to eq(%w[Dziesiąta Dwudziesta Trzydziesta])
      expect(response.body).not_to include('Wszystko wydrukowane')
    end

    it 'shows badges, the label page link and one-tap print forms returning to the list' do
      both = create(:library_item, item_id: 10, title: 'Obie', label_status: :needed, flag_needed: true, countries: ['Polska'])
      flag_only = create(:library_item, item_id: 11, title: 'Tylko flaga', label_status: :present, flag_needed: true,
                                         countries: %w[Słowacja Czechy])

      get labels_admin_inventory_path(inventory)

      both_card, flag_card = cards
      expect(both_card.css('.library-badge').map(&:text)).to eq(['Brak etykiety', 'Flaga: PL'])
      expect(both_card.at_xpath('.//a[normalize-space()="Pokaż etykietę"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, both.id))
      forms = both_card.css('form')
      expect(forms.map { |form| form.at_css('input[name="printed"]')['value'] }).to eq(%w[label flag])
      expect(forms.map { |form| form.at_css('button').text.strip }).to eq(['Wydrukowano', 'Flaga wydrukowana'])
      forms.each do |form|
        expect(form['action']).to eq(admin_inventory_item_label_path(inventory, both.id))
        expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
        expect(form.at_css('input[name="return_to"]')['value']).to eq('list')
      end

      expect(flag_card.css('.library-badge').map(&:text)).to eq(['Flaga: SK, CZ'])
      expect(flag_card.at_xpath('.//a[normalize-space()="Pokaż etykietę"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, flag_only.id))
      expect(flag_card.css('form').map { |form| form.at_css('input[name="printed"]')['value'] }).to eq(['flag'])
    end

    it 'shows "brak kraju" and an Dodaj kraj link instead of the flag print form for a flag without a country' do
      item = create(:library_item, item_id: 12, title: 'Bez kraju', label_status: :present, flag_needed: true)

      get labels_admin_inventory_path(inventory)

      card = cards.first
      expect(card.css('.library-badge').map(&:text)).to eq(['Flaga: brak kraju'])
      expect(card.at_xpath('.//a[normalize-space()="Dodaj kraj"]')['href'])
        .to eq(admin_inventory_item_label_path(inventory, item.id))
      expect(card.at_xpath('.//button[normalize-space()="Flaga wydrukowana"]')).to be_nil
      expect(card.css('input[name="printed"]')).to be_empty
    end

    it 'shows an empty state with a link back to the working screen' do
      create(:library_item, label_status: :present)

      get labels_admin_inventory_path(inventory)

      expect(response.body).to include('Wszystko wydrukowane')
      expect(cards).to be_empty
      expect(link('Wróć do pracy')['href']).to eq(admin_inventory_path(inventory))
    end

    it 'links back to the report for a closed round' do
      closed = create(:library_inventory, :closed)

      get labels_admin_inventory_path(closed)

      expect(response).to have_http_status(:ok)
      expect(link('Wróć do raportu')['href']).to eq(report_admin_inventory_path(closed))
    end

    describe 'direct printing' do
      let(:container) { page.at_css('[data-label-printer]') }
      let(:batch) { page.at_css('[data-print-all]') }

      def flag_png_path_for(record, country)
        admin_inventory_item_label_path(inventory, record.id, format: :png, country: country)
      end

      def mark(record, printed)
        { 'url' => admin_inventory_item_label_path(inventory, record.id),
          'params' => { 'printed' => printed, 'return_to' => 'list' } }
      end

      it 'collects every job in number order: label first, then flags, marking each book\'s last job per kind' do
        both = create(:library_item, item_id: 20, title: 'Obie', label_status: :needed, flag_needed: true,
                                     countries: %w[Polska Słowacja])
        label_only = create(:library_item, item_id: 30, title: 'Tylko etykieta', label_status: :needed)
        flag_only = create(:library_item, item_id: 10, title: 'Tylko flaga', label_status: :present, flag_needed: true,
                                          countries: ['Czechy'])

        get labels_admin_inventory_path(inventory)

        expect(page.css('[data-label-printer]').size).to eq(1)
        expect(batch.text.strip).to eq('Drukuj wszystko (5)')
        expect(batch['type']).to eq('button')
        jobs = JSON.parse(batch['data-jobs'])
        expect(jobs.map { |job| job['title'] }).to eq(
          ['Flaga: CZ', '#20 Obie', 'Flaga: PL', 'Flaga: SK', '#30 Tylko etykieta']
        )
        expect(jobs.map { |job| job['png'] }).to eq(
          [flag_png_path_for(flag_only, 'Czechy'),
           admin_inventory_item_label_path(inventory, both.id, format: :png),
           flag_png_path_for(both, 'Polska'), flag_png_path_for(both, 'Słowacja'),
           admin_inventory_item_label_path(inventory, label_only.id, format: :png)]
        )
        expect(jobs.map { |job| job['mark'] }).to eq(
          [mark(flag_only, 'flag'), mark(both, 'label'), nil, mark(both, 'flag'), mark(label_only, 'label')]
        )
        expect(jobs.map { |job| job['mark'] && job['mark']['params']['return_to'] }.compact.uniq).to eq(['list'])
      end

      it 'contributes no job for a flag without a country or without a supported country' do
        create(:library_item, item_id: 10, title: 'Bez kraju', label_status: :present, flag_needed: true)
        create(:library_item, item_id: 11, title: 'Atlantyda', label_status: :present, flag_needed: true)
          .update_columns(countries: ['Atlantyda'])
        labelled = create(:library_item, item_id: 12, title: 'Z etykietą', label_status: :needed)

        get labels_admin_inventory_path(inventory)

        expect(batch.text.strip).to eq('Drukuj wszystko (1)')
        jobs = JSON.parse(batch['data-jobs'])
        expect(jobs.map { |job| job['title'] }).to eq(['#12 Z etykietą'])
        expect(jobs.first['mark']).to eq(mark(labelled, 'label'))
        expect(cards.size).to eq(3)
        expect(cards.first.at_xpath('.//button[normalize-space()="Drukuj"]')).to be_nil
        expect(link('Dodaj kraj')).to be_present
      end

      it 'offers a per-book print button: single job or a batch of that book\'s jobs' do
        both = create(:library_item, item_id: 10, title: 'Obie', label_status: :needed, flag_needed: true,
                                     countries: ['Polska'])
        flags = create(:library_item, item_id: 11, title: 'Dwie flagi', label_status: :present, flag_needed: true,
                                      countries: %w[Polska Słowacja])
        solo = create(:library_item, item_id: 12, title: 'Solo', label_status: :needed)

        get labels_admin_inventory_path(inventory)

        both_card, flags_card, solo_card = cards
        both_button = both_card.at_xpath('.//button[normalize-space()="Drukuj"]')
        expect(both_button.attributes.key?('data-print-all')).to be(true)
        both_marks = JSON.parse(both_button['data-jobs']).map { |job| job['mark'] }
        expect(both_marks).to eq([mark(both, 'label'), mark(both, 'flag')])

        flags_button = flags_card.at_xpath('.//button[normalize-space()="Drukuj"]')
        expect(JSON.parse(flags_button['data-jobs']).map { |job| job['mark'] }).to eq([nil, mark(flags, 'flag')])

        solo_button = solo_card.at_xpath('.//button[normalize-space()="Drukuj"]')
        expect(solo_button.attributes.key?('data-print-job')).to be(true)
        expect(solo_button.attributes.key?('data-print-all')).to be(false)
        job = JSON.parse(solo_button['data-print-job'])
        expect(job['title']).to eq('#12 Solo')
        expect(job['png']).to eq(admin_inventory_item_label_path(inventory, solo.id, format: :png))
        expect(job['mark']).to eq(mark(solo, 'label'))
      end

      it 'renders status, hidden unsupported hint and flip checkbox and keeps the manual forms' do
        item = create(:library_item, item_id: 10, label_status: :needed, flag_needed: true, countries: ['Polska'])

        get labels_admin_inventory_path(inventory)

        expect(container.at_css('p[data-printer-status][role="status"][aria-live="polite"]')).to be_present
        expect(container.at_css('p[data-printer-unsupported][hidden]')).to be_present
        expect(container.at_css('label > input[type="checkbox"][data-printer-flip]')).to be_present
        expect(button('Wydrukowano').ancestors('form').first['action'])
          .to eq(admin_inventory_item_label_path(inventory, item.id))
        expect(button('Flaga wydrukowana')).to be_present
        expect(link('Pokaż etykietę')).to be_present
      end

      it 'loads the NIIMBOT library before the print script, both deferred' do
        create(:library_item, item_id: 10, label_status: :needed)

        get labels_admin_inventory_path(inventory)

        scripts = print_scripts
        expect(scripts.map { |node| node['src'] }.first).to eq('/vendor/niimbluelib-0.49.1.min.js')
        expect(scripts.last['src']).to include('library_label_print')
        expect(scripts.size).to eq(2)
        expect(scripts.map { |node| node.attributes.key?('defer') }).to eq([true, true])
      end

      it 'hides the batch button for an empty list but still loads the scripts' do
        create(:library_item, item_id: 10, label_status: :present)

        get labels_admin_inventory_path(inventory)

        expect(page.css('[data-print-all], [data-print-job]')).to be_empty
        expect(page.text).not_to include('Drukuj wszystko')
        expect(page.css('script[src]').map { |node| node['src'] }).to include('/vendor/niimbluelib-0.49.1.min.js')
      end
    end

    it 'drops a book from the list after it is printed' do
      patch label_path, params: { printed: 'label', return_to: 'list' }
      follow_redirect!

      expect(response.body).to include('Zapisano: etykieta wydrukowana', 'Wszystko wydrukowane')
    end
  end
end
