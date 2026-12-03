# frozen_string_literal: true

require 'rails_helper'

# The "Etykiety" section of the book screen (print the number / the countries, add or remove countries) and
# the label endpoint behind it. There is no print state: nothing records that a label was printed.
RSpec.describe 'Library item labels', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:item) { create(:library_item, item_id: 1234, title: 'Tatry zimą') }
  let(:label_path) { admin_inventory_item_label_path(inventory, item.id) }
  let(:book_path) { lookup_admin_inventory_path(inventory, number: 1234, selected_item_id: item.id) }
  let(:page) { Nokogiri::HTML(response.body) }
  let(:default_countries) { Library::ItemRecord::DEFAULT_FREQUENT_COUNTRIES }
  let(:section) { page.at_css('section[data-label-printer]') }

  def png_path(country: nil)
    admin_inventory_item_label_path(inventory, item.id, format: :png, **{ country: country }.compact)
  end

  def block(title)
    section.css('.library-label-block').find { |node| node.at_css('h3').text == title }
  end

  def open_book
    get book_path
  end

  describe 'Etykiety section on the book screen' do
    before { sign_in librarian }

    it 'is one card wrapped in the print container with the status line and the unsupported hint' do
      open_book

      expect(response).to have_http_status(:ok)
      expect(page.css('[data-label-printer]').size).to eq(1)
      expect(section.at_css('h2').text).to eq('Etykiety')
      expect(section['aria-labelledby']).to eq(section.at_css('h2')['id'])
      status = section.at_css('p[data-printer-status][role="status"][aria-live="polite"]')
      expect(status).to be_present
      hint = section.at_css('p[data-printer-unsupported]')
      expect(hint.has_attribute?('hidden')).to be(true)
      expect(hint.text).to eq('Druk wymaga przeglądarki Bluefy (iPhone) lub Chrome.')
    end

    it 'has none of the explanatory hints' do
      open_book

      expect(response.body).not_to include('Pierwsze drukowanie', 'Wybierz kraj poniżej', 'jeśli etykieta wychodzi',
                                           'NIIMBOT', 'pobrać PNG')
      expect(section.css('.library-muted')).to be_empty
      expect(section.at_css('[aria-describedby]')).to be_nil
    end

    it 'keeps the flip checkbox inside a collapsed Ustawienia druku details' do
      open_book

      details = section.at_css('details')
      expect(details['open']).to be_nil
      expect(details.at_css('summary').text).to eq('Ustawienia druku')
      flip = details.at_css('label > input[type="checkbox"][data-printer-flip]')
      expect(flip.parent.text.strip).to eq('Odwróć kierunek wydruku')
      expect(details.children.select(&:element?).map(&:name)).to eq(%w[summary label])
      expect(section.css('[data-printer-flip]').size).to eq(1)
    end

    it 'has two blocks: Numer and Kraj, titled for screen readers only' do
      open_book

      titles = section.css('.library-label-block h3')
      expect(titles.map(&:text)).to eq(%w[Numer Kraj])
      expect(titles.map { |title| title['class'] }).to all(include('library-visually-hidden'))
    end

    describe 'Numer block' do
      it 'shows the number big and one print button with a single job for the number label' do
        open_book

        number = block('Numer')
        expect(number.at_css('.library-label-block__value').text.strip).to eq('#1234')
        button = number.at_css('button')
        expect(button.text.strip).to eq('Drukuj numer')
        expect(button['type']).to eq('button')
        expect(button['class']).to include('library-button--primary-large')
        expect(button.has_attribute?('data-print-job')).to be(true)
        expect(JSON.parse(button['data-job']))
          .to eq('png' => png_path, 'title' => '#1234 Tatry zimą', 'mark' => nil)
      end

      it 'prints the number label without any country' do
        item.update_columns(countries: %w[Polska Słowacja])

        open_book

        job = JSON.parse(block('Numer').at_css('button')['data-job'])
        expect(job['png']).not_to include('country')
      end
    end

    describe 'Kraj block' do
      it 'renders a disabled print button without a hint when the book has no country' do
        open_book

        country = block('Kraj')
        button = country.at_css('button[type="button"]')
        expect(button.text.strip).to eq('Drukuj kraj')
        expect(button.has_attribute?('disabled')).to be(true)
        expect(button['data-print-job']).to be_nil
        expect(button['data-print-all']).to be_nil
        expect(country.at_css('small, .library-muted')).to be_nil
        expect(country.css('form')).to be_empty
      end

      it 'renders a single job titled Kraj: PL for exactly one country' do
        item.update_columns(countries: ['Polska'])

        open_book

        country = block('Kraj')
        button = country.at_css('button[data-print-job]')
        expect(button.text.strip).to eq('Drukuj kraj')
        expect(button.has_attribute?('data-print-job')).to be(true)
        expect(button.has_attribute?('disabled')).to be(false)
        expect(country.at_css('button[data-print-all]')).to be_nil
        expect(JSON.parse(button['data-job']))
          .to eq('png' => png_path(country: 'Polska'), 'title' => 'Kraj: PL', 'mark' => nil)
        expect(country.at_css('.library-muted')).to be_nil
      end

      it 'renders one batch button with a job per country for two or more countries' do
        item.update_columns(countries: %w[Polska Słowacja])

        open_book

        country = block('Kraj')
        button = country.at_css('button[data-print-all]')
        expect(button.text.strip).to eq('Drukuj kraj')
        expect(button.has_attribute?('data-print-all')).to be(true)
        expect(country.at_css('button[data-print-job]')).to be_nil
        expect(JSON.parse(button['data-jobs'])).to eq(
          [{ 'png' => png_path(country: 'Polska'), 'title' => 'Kraj: PL', 'mark' => nil },
           { 'png' => png_path(country: 'Słowacja'), 'title' => 'Kraj: SK', 'mark' => nil }]
        )
      end

      it 'makes the print buttons at least 4rem tall (64px)' do
        item.update_columns(countries: ['Polska'])

        open_book

        section.css('.library-label-block > button').each do |button|
          expect(button['class']).to include('library-button--primary-large')
        end
        css = Rails.application.assets.find_asset('library.css').to_s
        expect(css).to match(/\.library-button--primary-large\s*\{[^}]*min-height:\s*4rem/)
      end

      it 'shows each country as a code badge that is a remove button of a small PATCH form' do
        item.update_columns(countries: %w[Polska Słowacja])

        open_book

        forms = block('Kraj').css('form')
        expect(forms.size).to eq(2)
        forms.zip(%w[Polska Słowacja], ['PL ×', 'SK ×']).each do |form, name, text|
          expect(form['action']).to eq(label_path)
          expect(form['method']).to eq('post')
          expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
          expect(form.at_css('input[type="hidden"][name="remove_country"]')['value']).to eq(name)
          button = form.at_css('button[type="submit"]')
          expect(button.text.strip).to eq(text)
          expect(button['aria-label']).to eq("Usuń kraj: #{name}")
          expect(button['class']).to include('library-badge')
        end
      end

      it 'shows the country name for a legacy country without a code and does not print it' do
        item.update_columns(countries: ['Atlantyda'])

        open_book

        expect(block('Kraj').at_css('form button').text.strip).to eq('Atlantyda ×')
        expect(block('Kraj').at_css('button[type="button"][disabled]')).to be_present
        expect(block('Kraj').at_css('[data-job], [data-jobs]')).to be_nil
      end
    end

    describe 'country picker' do
      let(:picker) { section.at_css('form.library-country-picker') }
      let(:picker_details) { section.at_css('details.library-country-details') }

      it 'is a library-details block titled Dodaj kraj that holds the picker form' do
        open_book

        expect(picker_details['class'].split).to include('library-details')
        expect(picker_details.at_css('summary').text).to eq('Dodaj kraj')
        expect(picker_details.at_css('form.library-country-picker')).to be_present
        expect(section.css('fieldset, legend')).to be_empty
      end

      it 'is open when the book has no country' do
        open_book

        expect(picker_details.has_attribute?('open')).to be(true)
        expect(picker_details.css('.library-country-chips button').size).to eq(10)
      end

      it 'is collapsed when the book already has a country' do
        item.update_columns(countries: ['Polska'])

        open_book

        expect(picker_details.has_attribute?('open')).to be(false)
        expect(picker_details.at_css('summary').text).to eq('Dodaj kraj')
        expect(picker_details.css('.library-country-chips button')).not_to be_empty
      end

      it 'is one PATCH form back to the book with one chip per frequent country' do
        open_book

        expect(picker['action']).to eq(label_path)
        expect(picker['method']).to eq('post')
        expect(picker.at_css('input[name="_method"]')['value']).to eq('patch')
        expect(picker.at_css('input[type="hidden"][name="return_to"]')['value']).to eq('book')
        chips = picker.css('.library-country-chips button')
        expect(chips.size).to eq(10)
        expect(chips.map { |chip| chip.text.strip }).to eq(default_countries)
        expect(chips.map { |chip| [chip['type'], chip['name'], chip['value']] })
          .to eq(default_countries.map { |name| ['submit', 'country[]', name] })
      end

      it 'offers exactly the frequent countries minus the ones the book has' do
        item.update_columns(countries: %w[Polska Słowacja])

        open_book

        chips = picker.css('.library-country-chips button').map { |chip| chip['value'] }
        expect(chips).to eq(default_countries - %w[Polska Słowacja])
        expect(chips.size).to eq(8)
      end

      it 'orders the chips by use, like Library::ItemRecord.frequent_countries' do
        create(:library_item, countries: %w[Nepal Peru])
        create(:library_item, countries: %w[Nepal Polska])

        open_book

        chips = picker.css('.library-country-chips button').map { |chip| chip['value'] }
        expect(chips).to eq(Library::ItemRecord.frequent_countries)
        expect(chips.first).to eq('Nepal')
      end

      it 'keeps the remaining catalog countries in a collapsed Inny kraj select with a Dodaj button' do
        item.update_columns(countries: ['Polska'])

        open_book

        details = picker.at_css('details.library-other-country')
        expect(details['open']).to be_nil
        expect(details.at_css('summary').text).to eq('Inny kraj')
        select = details.at_css('select[name="country[]"]')
        label = details.at_css("label[for='#{select['id']}']")
        expect(label.text).to eq('Wybierz z listy')
        expect(label['class']).to include('library-visually-hidden')
        options = select.css('option')
        expect(options.first.text).to eq('Wybierz kraj')
        expect(options.first['value']).to eq('')
        chips = picker.css('.library-country-chips button').map { |chip| chip['value'] }
        expect(options.drop(1).map { |option| option['value'] })
          .to eq(Library::Catalog::COUNTRIES - ['Polska'] - chips)
        submit = details.at_css('input[type="submit"]')
        expect(submit['value']).to eq('Dodaj')
        expect(submit['name']).to be_nil
      end

      it 'has unique ids and no stray form attributes' do
        item.update_columns(countries: ['Polska'])

        open_book

        ids = page.css('[id]').map { |node| node['id'] }
        expect(ids).to eq(ids.uniq)
        expect(page.css('[form]')).to be_empty
      end
    end

    it 'renders no script tags in the page body and none of the removed label state UI' do
      item.update_columns(countries: ['Polska'])

      open_book

      expect(page.css('body script')).to be_empty
      expect(response.body).not_to include('Stan etykiety', 'Wydrukowano', 'Do wydruku',
                                                'Brak etykiety', 'Etykieta jest')
      expect(page.css('input[name="label_status"], input[name="flag_needed"]')).to be_empty
      expect(page.at_xpath('//a[normalize-space()="Etykieta"]')).to be_nil
    end
  end

  describe 'PATCH label' do
    before { sign_in librarian }

    it 'adds a country from a chip and redirects 303 to the book screen' do
      patch label_path, params: { country: ['Polska'], return_to: 'book' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(book_path)
      expect(flash[:notice]).to eq('Dodano kraj')
      expect(item.reload.countries).to eq(['Polska'])
    end

    it 'accepts a single String country' do
      patch label_path, params: { country: 'Czechy' }

      expect(item.reload.countries).to eq(['Czechy'])
    end

    it 'adds a country chosen in the Inny kraj select next to a blank chip value' do
      item.update_columns(countries: ['Polska'])

      patch label_path, params: { country: ['', 'Nepal'] }

      expect(item.reload.countries).to eq(%w[Polska Nepal])
      expect(flash[:notice]).to eq('Dodano kraj')
    end

    it 'ignores a duplicate country' do
      item.update_columns(countries: ['Polska'])

      patch label_path, params: { country: %w[Polska Polska] }

      expect(response).to redirect_to(book_path)
      expect(flash[:notice]).to eq('Dodano kraj')
      expect(item.reload.countries).to eq(['Polska'])
    end

    it 'removes a country' do
      item.update_columns(countries: %w[Polska Słowacja])

      patch label_path, params: { remove_country: 'Polska' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(book_path)
      expect(flash[:notice]).to eq('Usunięto kraj')
      expect(item.reload.countries).to eq(['Słowacja'])
    end

    it 'removing a country the book does not have is harmless' do
      item.update_columns(countries: ['Polska'])

      patch label_path, params: { remove_country: 'Nepal' }

      expect(response).to redirect_to(book_path)
      expect(item.reload.countries).to eq(['Polska'])
    end

    it 'rejects an unknown country with an alert and writes nothing' do
      item.update_columns(countries: ['Polska'])

      patch label_path, params: { country: %w[Czechy Atlantyda] }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(book_path)
      expect(flash[:alert]).to eq('Wybierz kraj z listy')
      expect(flash[:notice]).to be_nil
      expect(item.reload.countries).to eq(['Polska'])
    end

    it 'asks to choose a country when the blank option was submitted' do
      patch label_path, params: { country: [''] }

      expect(response).to redirect_to(book_path)
      expect(flash[:alert]).to eq('Wybierz kraj z listy')
      expect(item.reload.countries).to be_empty
    end

    it 'asks to choose a country when nothing was submitted' do
      patch label_path

      expect(response).to redirect_to(book_path)
      expect(flash[:alert]).to eq('Wybierz kraj z listy')
    end

    it 'ignores the old label state params' do
      patch label_path, params: { country: 'Polska', label_status: 'needed', flag_needed: '1', printed: 'label' }

      expect(item.reload.countries).to eq(['Polska'])
      expect(item.label_status).to eq(0)
      expect(item.flag_needed).to be(false)
      expect(item.label_printed_at).to be_nil
    end

    it 'adds and removes for a closed inventory and redirects to the report' do
      closed = create(:library_inventory, :closed)
      item.update_columns(countries: ['Polska'])

      patch admin_inventory_item_label_path(closed, item.id), params: { country: 'Czechy' }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(report_admin_inventory_path(closed))
      expect(flash[:notice]).to eq('Dodano kraj')

      patch admin_inventory_item_label_path(closed, item.id), params: { remove_country: 'Polska' }

      expect(response).to redirect_to(report_admin_inventory_path(closed))
      expect(item.reload.countries).to eq(['Czechy'])
    end

    it 'redirects to the inventory for a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      patch admin_inventory_item_label_path(inventory, nameless.id), params: { country: 'Polska' }

      expect(response).to redirect_to(admin_inventory_path(inventory))
      expect(nameless.reload.countries).to eq(['Polska'])
    end

    it 'shows the new country on the book screen after the redirect' do
      patch label_path, params: { country: 'Słowacja' }
      follow_redirect!

      expect(response.body).to include('Dodano kraj')
      expect(page.at_css("form button[aria-label='Usuń kraj: Słowacja']").text.strip).to eq('SK ×')
      expect(page.css('.library-country-chips button').map { |chip| chip['value'] }).not_to include('Słowacja')
    end

    it 'requires the library role' do
      sign_out librarian
      sign_in create(:user)

      patch label_path, params: { country: 'Polska' }

      expect(response).to redirect_to(root_path)
      expect(item.reload.countries).to be_empty
    end
  end

  describe 'GET label (HTML)' do
    before { sign_in librarian }

    it 'redirects 303 to the book screen' do
      get label_path

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(book_path)
    end

    it 'redirects to the report for a closed inventory' do
      closed = create(:library_inventory, :closed)

      get admin_inventory_item_label_path(closed, item.id)

      expect(response).to redirect_to(report_admin_inventory_path(closed))
    end

    it 'redirects to the inventory for a book without a number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id)

      expect(response).to redirect_to(admin_inventory_path(inventory))
    end

    it 'redirects a user without the library role away' do
      sign_out librarian
      sign_in create(:user)

      get label_path

      expect(response).to redirect_to(root_path)
    end
  end

  describe 'GET label PNG' do
    before { sign_in librarian }

    def png_size(body)
      body = body.b
      expect(body.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
      body.byteslice(16, 8).unpack('NN')
    end

    it 'serves a 320x96 number PNG inline' do
      get png_path

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/png')
      expect(response.headers['Content-Disposition']).to start_with('inline')
      expect(response.headers['Content-Disposition']).to include('etykieta-1234.png')
      expect(png_size(response.body)).to eq([320, 96])
    end

    it 'serves a 320x96 country PNG without depending on the book countries' do
      expect(item.countries).to be_empty

      get png_path(country: 'Słowacja')

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('image/png')
      expect(response.headers['Content-Disposition']).to include('flaga-sk.png')
      expect(png_size(response.body)).to eq([320, 96])
    end

    it 'returns 404 for a book without a library number' do
      nameless = create(:library_item, item_id: nil)

      get admin_inventory_item_label_path(inventory, nameless.id, format: :png)
      expect(response).to have_http_status(:not_found)

      get admin_inventory_item_label_path(inventory, nameless.id, format: :png, country: 'Polska')
      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 for a country without a flag' do
      get png_path(country: 'Atlantyda')

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses both images to a user without the library role' do
      sign_out librarian
      sign_in create(:user)

      get png_path
      expect(response).to have_http_status(:forbidden)

      get png_path(country: 'Polska')
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'removed print queue' do
    before { sign_in librarian }

    it 'has no labels route' do
      expect(Rails.application.routes.url_helpers).not_to respond_to(:labels_admin_inventory_path)
      expect { get "/admin/inventories/#{inventory.id}/labels" }.to raise_error(ActionController::RoutingError)
    end

    it 'shows none of the removed texts on any library page' do
      item.update_columns(countries: %w[Polska Słowacja])
      create(:library_item_reservation, item: item)
      create(:library_inventory_check, inventory: inventory, item: item)
      closed = create(:library_inventory, :closed)
      pages = [admin_inventories_path, admin_inventory_path(inventory), book_path,
               report_admin_inventory_path(inventory), report_admin_inventory_path(closed),
               admin_inventory_item_scans_path(inventory, item.id), admin_inventory_path(inventory, new_item: 1),
               admin_inventory_path(inventory, checked_item_id: item.id)]

      pages.each do |path|
        get path
        body = response.status == 200 ? response.body : ''
        expect(body).not_to include('Do wydruku', 'Wydrukowano', 'Stan etykiety'), "#{path} still shows a removed text"
      end
    end
  end
end
