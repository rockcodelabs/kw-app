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

    it 'shows a flag card with preview, download and open links for every country of the book' do
      item.update_columns(countries: %w[Polska Słowacja])

      get label_path

      expect(flag_section.at_css('h2').text).to eq('Flaga kraju')
      expect(flag_section.text).to include('Drukarka jest czarno-biała: flaga jest rastrowana, kod kraju obok pomaga odróżnić kolory.')
      cards = flag_section.css('article.library-flag-card')
      expect(cards.map { |card| card.at_css('h3').text }).to eq(%w[Polska Słowacja])
      { 'Polska' => 'pl', 'Słowacja' => 'sk' }.each_with_index do |(country, code), index|
        card = cards[index]
        image = card.at_css('img.library-flag-preview__image')
        expect(image['src']).to eq(flag_png_path(country))
        expect(image['src']).to include('.png', "country=#{CGI.escape(country)}")
        expect(image['alt']).to eq("Flaga: #{country}")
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
      expect(flag_section.at_css('select')).to be_nil
    end

    it 'skips a country that has no flag' do
      item.update_columns(countries: %w[Atlantyda Polska])

      get label_path

      expect(flag_section.css('article.library-flag-card').map { |card| card.at_css('h3').text }).to eq(['Polska'])
      expect(flag_section.text).not_to include('Atlantyda')
      expect(page.css('img[src*="Atlantyda"]')).to be_empty
    end

    it 'asks for a country when the book has none and offers a required select form' do
      get label_path

      expect(flag_section.css('article.library-flag-card')).to be_empty
      expect(flag_section.at_css('.library-callout').text).to include('Książka nie ma kraju. Wybierz kraj, aby przygotować flagę.')
      form = flag_section.at_xpath('.//button[normalize-space()="Zapisz kraj i przygotuj flagę"]').ancestors('form').first
      expect(form['action']).to eq(label_path)
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="flag_needed"]')['value']).to eq('1')
      select = form.at_css('select[name="country"]')
      expect(select['required']).to be_present
      options = select.css('option')
      expect(options.first.text).to eq('Wybierz kraj')
      expect(options.first['value']).to eq('')
      expect(options.drop(1).map { |option| option['value'] }).to eq(Library::Catalog::COUNTRIES)
      expect(page.css('select[name="country"]').size).to eq(1)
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

    it 'lets the librarian add one more country in the state form' do
      item.update_columns(countries: ['Polska'])

      get label_path

      state_form = button('Zapisz stan etykiety').ancestors('form').first
      expect(state_form.at_css('.library-country-list').text).to eq('Kraj: Polska')
      expect(state_form.at_xpath('.//label[normalize-space()="Dodaj kraj"]')).to be_present
      expect(state_form.at_css('select[name="country"]')['required']).to be_nil
      expect(state_form.at_css('label.library-checkbox').text.strip).to eq('Dodatkowo: flaga kraju do wydruku')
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
      expect(flash[:alert]).to be_present
      item.reload
      expect(item.countries).to be_empty
      expect(item.flag_needed).to be(false)
    end

    it 'has unique element ids with and without countries' do
      get label_path
      ids = page.css('[id]').map { |node| node['id'] }
      expect(ids).to eq(ids.uniq)

      item.update_columns(countries: %w[Polska Słowacja], flag_needed: true)
      get label_path
      ids = Nokogiri::HTML(response.body).css('[id]').map { |node| node['id'] }
      expect(ids).to include('label-page-country')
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
      expect(both_card.css('.library-badge').map(&:text)).to eq(['Brak etykiety', 'Flaga: Polska'])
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

      expect(flag_card.css('.library-badge').map(&:text)).to eq(['Flaga: Słowacja, Czechy'])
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

    it 'drops a book from the list after it is printed' do
      patch label_path, params: { printed: 'label', return_to: 'list' }
      follow_redirect!

      expect(response.body).to include('Zapisano: etykieta wydrukowana', 'Wszystko wydrukowane')
    end
  end
end
