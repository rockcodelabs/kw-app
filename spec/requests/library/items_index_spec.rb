# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library member index', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }

  before { sign_in member }

  def row_for(title)
    Nokogiri::HTML(response.body).css('tbody tr').find { |row| row.text.include?(title) }
  end

  def titles
    Nokogiri::HTML(response.body).css('tbody tr td:nth-child(4) a').map(&:text)
  end

  describe 'original title and publisher' do
    let!(:item) { create(:library_item, title: 'Tatry Wysokie', original_title: 'High Tatras', publisher: 'Explo') }

    it 'shows the original title under the title' do
      get library_items_path

      expect(row_for('Tatry Wysokie').text).to include('High Tatras')
    end

    it 'finds a book by its original title and by its publisher' do
      create(:library_item, title: 'Inna książka')

      get library_items_path, params: { q: { title_or_original_title_or_publisher_or_description_cont: 'High' } }
      expect(titles).to eq(['Tatry Wysokie'])

      get library_items_path, params: { q: { title_or_original_title_or_publisher_or_description_cont: 'Explo' } }
      expect(titles).to eq(['Tatry Wysokie'])
    end
  end

  describe 'country flags' do
    let!(:guide) { create(:library_item, title: 'Tatry Wysokie', countries: %w[Polska Słowacja]) }
    let!(:plain) { create(:library_item, title: 'Technika lodowa', countries: []) }

    it 'shows one flag per country next to the title, named for screen readers' do
      get library_items_path

      flags = row_for('Tatry Wysokie').css('span.flag-icon')
      expect(flags.map { |flag| flag['class'].split })
        .to match_array([include('flag-icon-pl'), include('flag-icon-sk')])
      expect(flags.map { |flag| flag['aria-label'] }).to match_array(%w[Polska Słowacja])
      expect(flags.map { |flag| flag['title'] }).to match_array(%w[Polska Słowacja])
    end

    it 'shows no flags for a book without a country' do
      get library_items_path

      expect(row_for('Technika lodowa').css('span.flag-icon')).to be_empty
    end

    it 'shows the name of a legacy country that has no flag instead of a flag' do
      guide.update_columns(countries: %w[Atlantyda])

      get library_items_path

      row = row_for('Tatry Wysokie')
      expect(row.css('span.flag-icon')).to be_empty
      expect(row.text).to include('Atlantyda')
    end
  end

  describe 'country filter' do
    let!(:poland) { create(:library_item, title: 'Tatry Wysokie', countries: %w[Polska Słowacja]) }
    let!(:nepal) { create(:library_item, title: 'Himalaje', countries: %w[Nepal]) }
    let!(:another_polish) { create(:library_item, title: 'Beskidy', countries: %w[Polska]) }
    let!(:none) { create(:library_item, title: 'Technika lodowa', countries: []) }

    let(:select) { Nokogiri::HTML(response.body).at_css('select#q_with_country') }

    it 'lists only the countries in use with a flag and the number of books, after a blank option' do
      get library_items_path

      options = select.css('option').map { |option| [option['value'], option.text] }
      expect(options).to eq(
        [['', 'Wszystkie kraje'],
         ['Polska', "\u{1F1F5}\u{1F1F1} Polska (2)"],
         ['Słowacja', "\u{1F1F8}\u{1F1F0} Słowacja (1)"],
         ['Nepal', "\u{1F1F3}\u{1F1F5} Nepal (1)"]]
      )
      expect(select['name']).to eq('q[with_country]')
    end

    it 'shows every book when no country is chosen' do
      get library_items_path

      expect(titles).to match_array(['Tatry Wysokie', 'Himalaje', 'Beskidy', 'Technika lodowa'])
    end

    it 'shows every book when the blank option is submitted' do
      get library_items_path, params: { q: { with_country: '' } }

      expect(titles.size).to eq(4)
    end

    it 'shows only the books of the chosen country, also when they have several, and keeps it selected' do
      get library_items_path, params: { q: { with_country: 'Polska' } }

      expect(titles).to match_array(['Beskidy', 'Tatry Wysokie'])
      expect(select.at_css('option[selected]')['value']).to eq('Polska')
    end

    it 'combines with the title search' do
      get library_items_path, params: { q: { with_country: 'Polska', title_or_description_cont: 'Beskidy' } }

      expect(titles).to eq(['Beskidy'])
    end

    it 'shows no books for a country nobody has, without an error' do
      get library_items_path, params: { q: { with_country: 'Peru' } }

      expect(response).to have_http_status(:ok)
      expect(titles).to be_empty
    end

    it 'keeps the chosen country in the sort links' do
      get library_items_path, params: { q: { with_country: 'Polska' } }

      sort_hrefs = Nokogiri::HTML(response.body).css('thead a').map { |link| CGI.unescape(link['href']) }
      expect(sort_hrefs).to all(include('q[with_country]=Polska'))
    end
  end

  describe 'shelf filter' do
    let!(:balkans) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia]) }
    let!(:poland) { create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska]) }
    let!(:unused) { create(:library_region, name: 'Azja', shelf_number: 10) }
    let!(:serbia_guide) { create(:library_item, :guide, title: 'Serbia wspinaczkowa', shelf: balkans) }
    let!(:serbia_guide_two) { create(:library_item, :guide, title: 'Durmitor', shelf: balkans) }
    let!(:tatra_guide) { create(:library_item, :guide, title: 'Tatry Wysokie', shelf: poland) }
    let!(:book) { create(:library_item, :book, title: 'Technika lodowa') }

    let(:select) { Nokogiri::HTML(response.body).at_css('select#q_with_region') }

    it 'lists only the shelves in use, in shelf order, with the number of books, after a blank option' do
      get library_items_path

      expect(select['name']).to eq('q[with_region]')
      expect(select.css('option').map { |option| [option['value'], option.text] }).to eq(
        [['', 'Wszystkie półki'],
         [poland.id.to_s, 'Półka 2 · Polska (1)'],
         [balkans.id.to_s, 'Półka 4 · Bałkany (2)']]
      )
      expect(Nokogiri::HTML(response.body).at_css('label[for=q_with_region]').text).to eq('Półka')
    end

    it 'shows every book when no shelf is chosen, or the blank option is submitted' do
      get library_items_path
      expect(titles.size).to eq(4)

      get library_items_path, params: { q: { with_region: '' } }
      expect(titles.size).to eq(4)
    end

    it 'shows only the books of the chosen shelf and keeps it selected' do
      get library_items_path, params: { q: { with_region: balkans.id } }

      expect(titles).to match_array(['Serbia wspinaczkowa', 'Durmitor'])
      expect(select.at_css('option[selected]')['value']).to eq(balkans.id.to_s)
    end

    it 'works for a shelf whose id is 1 (Ransack reads 1 as a boolean)' do
      first = create(:library_region, id: 1, name: 'Pierwsza', shelf_number: 1)
      on_first = create(:library_item, :guide, title: 'Na pierwszej', shelf: first)

      get library_items_path, params: { q: { with_region: '1' } }

      expect(response).to have_http_status(:ok)
      expect(titles).to eq([on_first.title])
    end

    it 'combines with the country filter and the title search' do
      serbia_guide.update_columns(countries: %w[Serbia])

      get library_items_path, params: { q: { with_region: balkans.id, with_country: 'Serbia' } }
      expect(titles).to eq(['Serbia wspinaczkowa'])

      get library_items_path, params: { q: { with_region: balkans.id, title_or_description_cont: 'Durmitor' } }
      expect(titles).to eq(['Durmitor'])
    end

    it 'shows no books for a shelf nobody is on, without an error' do
      get library_items_path, params: { q: { with_region: unused.id } }

      expect(response).to have_http_status(:ok)
      expect(titles).to be_empty
    end

    it 'keeps the chosen shelf in the sort links' do
      get library_items_path, params: { q: { with_region: balkans.id } }

      sort_hrefs = Nokogiri::HTML(response.body).css('thead a').map { |link| CGI.unescape(link['href']) }
      expect(sort_hrefs).to all(include("q[with_region]=#{balkans.id}"))
    end

    it 'keeps the country filter working next to the shelf filter' do
      get library_items_path

      expect(Nokogiri::HTML(response.body).at_css('select#q_with_country')).to be_present
    end
  end

  describe 'covers' do
    let!(:covered) { create(:library_item, title: 'Z okładką') }
    let!(:cover) { create(:library_scan, :cover, item: covered) }
    let!(:bare) { create(:library_item, title: 'Bez zdjęć') }

    it 'shows the small cover that opens the full image in a reveal' do
      get library_items_path

      row = row_for('Z okładką')
      thumb = row.at_css('img.library-cover')
      expect(thumb['src']).to eq(cover.image.card.url)
      expect(thumb['alt']).to eq('Okładka: Z okładką')
      expect(thumb['data-toggle']).to eq("library-cover-#{covered.id}")

      reveal = row.at_css("div#library-cover-#{covered.id}[data-reveal]")
      expect(reveal.at_css('img')['src']).to eq(cover.image.url)
      expect(reveal.at_css('button[data-close]')['aria-label']).to eq('Zamknij')
    end

    it 'shows nothing for a book without photos' do
      get library_items_path

      expect(row_for('Bez zdjęć').css('img, .reveal')).to be_empty
    end

    it 'uses the first scan when the book has no cover' do
      other = create(:library_scan, item: bare, kind: :contents)

      get library_items_path

      expect(row_for('Bez zdjęć').at_css('img.library-cover')['src']).to eq(other.image.card.url)
    end

    it 'loads the scans of the whole page with one query' do
      create_list(:library_item, 4).each { |item| create(:library_scan, item: item) }
      queries = []
      counter = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('library_item_scans') }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get library_items_path }

      expect(queries.size).to eq(1)
    end
  end

  it 'needs a signed in member' do
    sign_out member

    get library_items_path

    expect(response).to redirect_to(new_user_session_path)
  end
end
