# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library member index', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }

  before { sign_in member }

  def html
    Nokogiri::HTML(response.body)
  end

  def cards
    html.css('.library-item-card')
  end

  def card_for(title)
    cards.find { |card| card.at_css('.library-item-card__title').text.strip == title }
  end

  def titles
    cards.map { |card| card.at_css('.library-item-card__title').text.strip }
  end

  describe 'cards' do
    let!(:guide) do
      create(:library_item, :guide, title: 'Tatry Wysokie', original_title: 'High Tatras', item_id: 4321,
                                    countries: %w[Polska Słowacja], publishment_at: Date.new(2019, 5, 1), reading_room: true)
    end

    it 'shows number, title, original title, flags, year and badges' do
      guide.authors << create(:library_author, name: 'Jan Kowalczyk')

      get library_items_path, params: { type: 'all' }

      card = card_for('Tatry Wysokie')
      expect(card.text).to include('#4321', 'High Tatras', 'Jan Kowalczyk', '2019', 'Dostępna', 'Tylko w czytelni')
      flags = card.css('span.flag-icon')
      expect(flags.map { |flag| flag['class'].split }).to match_array([include('flag-icon-pl'), include('flag-icon-sk')])
      expect(flags.map { |flag| flag['aria-label'] }).to match_array(%w[Polska Słowacja])
      expect(card.at_css('a.library-item-card__cover')['href']).to eq(ksiazka_path(guide.slug))
    end

    it 'marks a lent out book' do
      create(:library_item_reservation, item: guide, back_at: nil)

      get library_items_path, params: { type: 'all' }

      expect(card_for('Tatry Wysokie').text).to include('Wypożyczona')
    end

    it 'shows the name of a legacy country without a flag' do
      guide.update_columns(countries: %w[Atlantyda])

      get library_items_path, params: { type: 'all' }

      expect(card_for('Tatry Wysokie').text).to include('Atlantyda')
      expect(card_for('Tatry Wysokie').css('span.flag-icon')).to be_empty
    end

    it 'shows the total count' do
      create(:library_item)

      get library_items_path, params: { type: 'all' }

      expect(html.at_css('.library-count').text).to include('Znaleziono: 2')
    end

    it 'shows an empty state with a way out' do
      get library_items_path, params: { q: 'zzzzqqq' }

      expect(cards).to be_empty
      expect(html.text).to include('Nic nie znaleziono')
    end

    it 'paginates' do
      create_list(:library_item, 25)

      get library_items_path, params: { type: 'all' }

      expect(cards.size).to eq(24)
      expect(html.css('.pagination')).not_to be_empty
    end
  end

  describe 'search' do
    let!(:mieg) { create(:library_item, title: 'Mięguszowiecki', publisher: 'Explo') }
    let!(:other) { create(:library_item, title: 'Technika lodowa', original_title: 'Ice Craft') }

    it 'ignores diacritics' do
      get library_items_path, params: { q: 'Mieguszowiecki' }

      expect(titles).to eq(['Mięguszowiecki'])
    end

    it 'finds by original title and publisher' do
      get library_items_path, params: { q: 'Ice' }
      expect(titles).to eq(['Technika lodowa'])

      get library_items_path, params: { q: 'Explo' }
      expect(titles).to eq(['Mięguszowiecki'])
    end

    it 'keeps the query in the box' do
      get library_items_path, params: { q: 'Ice' }

      expect(html.at_css('input[name=q]')['value']).to eq('Ice')
    end
  end

  describe 'default type' do
    let!(:guide) { create(:library_item, :guide, title: 'Przewodnik') }
    let!(:book) { create(:library_item, :book, title: 'Książka') }

    it 'shows the guides when no type is given' do
      get library_items_path

      expect(titles).to eq(['Przewodnik'])
      expect(html.css('.library-type-chips a').reject { |link| link['class'].include?('hollow') }.map(&:text)).to eq(['Przewodniki'])
    end

    it 'shows every type for type=all and marks Wszystkie' do
      get library_items_path, params: { type: 'all' }

      expect(titles).to match_array(%w[Przewodnik Książka])
      expect(html.css('.library-type-chips a').reject { |link| link['class'].include?('hollow') }.map(&:text)).to eq(['Wszystkie'])
    end

    it 'searches every type when there is a search text and no type' do
      get library_items_path, params: { q: 'Książka' }

      expect(titles).to eq(['Książka'])
    end

    it 'keeps type=all in the remove-filter links' do
      get library_items_path, params: { type: 'all', available: '1' }

      expect(html.at_css('.library-active-filters a.label')['href']).to eq(library_items_path(type: 'all'))
    end
  end

  describe 'icons' do
    it 'shows the type, availability and reading room as coloured icons with a name for screen readers' do
      item = create(:library_item, :guide, title: 'Ikony', reading_room: true)
      create(:library_item_reservation, item: item, back_at: nil)

      get library_items_path, params: { type: 'all' }

      badges = card_for('Ikony').css('.library-badge')
      expect(badges.map { |badge| badge['title'] }).to eq(['Przewodnik', 'Wypożyczona', 'Tylko w czytelni'])
      expect(badges.map { |badge| badge['class'].split.last }).to eq(%w[library-badge--blue library-badge--red library-badge--orange])
      expect(badges.map { |badge| badge.at_css('i')['class'] }).to eq(%w[fi-compass fi-x fi-book-bookmark])
    end
  end

  describe 'compact cards' do
    it 'leaves the type icon out when the list is already filtered to one type, and keeps the rest' do
      create(:library_item, :guide, title: 'Przewodnik', reading_room: true)

      get library_items_path

      badges = card_for('Przewodnik').css('.library-badge').map { |badge| badge['title'] }
      expect(badges).to eq(['Dostępna w klubie', 'Tylko w czytelni'])
    end

    it 'shows the year and the number on one line and wraps the whole page in one container' do
      create(:library_item, :guide, title: 'Z rokiem', item_id: 12, publishment_at: Date.new(2010, 1, 1))

      get library_items_path

      line = card_for('Z rokiem').at_css('.library-item-card__number')
      expect(line.text).to include('#12')
      expect(line.at_css('.library-item-card__year').text).to eq('2010')
      expect(html.css('.row > .column.library-index').size).to eq(1)
    end

    it 'puts the type buttons and the count in one toolbar' do
      get library_items_path

      expect(html.css('.library-toolbar .library-type-chips a').size).to eq(4)
      expect(html.at_css('.library-toolbar .library-count').text).to include('Znaleziono:')
    end
  end

  describe 'type chips' do
    let!(:guide) { create(:library_item, :guide, title: 'Przewodnik') }
    let!(:book) { create(:library_item, :book, title: 'Książka') }

    it 'filters by type and marks the active chip' do
      get library_items_path, params: { type: 'guide' }

      expect(titles).to eq(['Przewodnik'])
      active = html.css('.library-type-chips a').reject { |link| link['class'].include?('hollow') }
      expect(active.map(&:text)).to eq(['Przewodniki'])
    end

    it 'keeps the search text in the chip links' do
      get library_items_path, params: { q: 'abc' }

      links = html.css('.library-type-chips a').map { |link| link['href'] }
      expect(links).to all(include('q=abc').or(eq(library_items_path)))
      expect(links.last).to include('type=magazine')
    end
  end

  describe 'country filter' do
    let!(:polish) { create(:library_item, title: 'Polska książka', countries: %w[Polska]) }
    let!(:slovak) { create(:library_item, title: 'Słowacka książka', countries: %w[Polska Słowacja]) }
    let!(:none) { create(:library_item, title: 'Bez kraju', countries: []) }

    it 'lists only the countries in use with a flag and the number of books' do
      get library_items_path, params: { type: 'all' }

      options = html.css('select#country option')
      expect(options.map(&:text)).to eq(['Wszystkie kraje', "#{Library::CountryFlag.emoji('Polska')} Polska (2)",
                                         "#{Library::CountryFlag.emoji('Słowacja')} Słowacja (1)"])
    end

    it 'shows only the books of the chosen country and shows a removable chip' do
      get library_items_path, params: { type: 'all', country: 'Słowacja' }

      expect(titles).to eq(['Słowacka książka'])
      expect(html.at_css('select#country option[selected]').text).to include('Słowacja')
      chip = html.at_css('.library-active-filters a.label')
      expect(chip.text).to include('Kraj: Słowacja')
      expect(chip['href']).to eq(library_items_path(type: 'all'))
    end

    it 'ignores a country that is not in the catalog' do
      get library_items_path, params: { type: 'all', country: 'Atlantyda' }

      expect(titles).to match_array(['Polska książka', 'Słowacka książka', 'Bez kraju'])
    end
  end

  describe 'shelf, tag, reading room and availability filters' do
    let!(:shelf) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Czarnogóra]) }
    let!(:on_shelf) { create(:library_item, :guide, title: 'Durmitor', region_id: shelf.id, reading_room: true) }
    let!(:off_shelf) { create(:library_item, :book, title: 'Gdzie indziej') }
    let!(:tag) { create(:library_tag, name: 'Trekking') }

    before { on_shelf.tags << tag }

    it 'lists all the shelves, also the empty ones' do
      create(:library_region, name: 'Pusta', shelf_number: 9)

      get library_items_path, params: { type: 'all' }

      expect(html.css('select#shelf option').map(&:text)).to eq(['Wszystkie półki', 'Półka 4 · Bałkany (1)', 'Półka 9 · Pusta (0)'])
    end

    it 'filters by shelf, tag and reading room' do
      get library_items_path, params: { type: 'all', shelf: shelf.id }
      expect(titles).to eq(['Durmitor'])

      get library_items_path, params: { type: 'all', tag: tag.id }
      expect(titles).to eq(['Durmitor'])
      expect(html.at_css('.library-active-filters').text).to include('Tag: Trekking')

      get library_items_path, params: { type: 'all', reading_room: '0' }
      expect(titles).to eq(['Gdzie indziej'])
    end

    it 'hides lent out books with available=1' do
      create(:library_item_reservation, item: off_shelf, back_at: nil)

      get library_items_path, params: { type: 'all', available: '1' }

      expect(titles).to eq(['Durmitor'])
    end

    it 'opens the filter panel only when a filter is active' do
      get library_items_path, params: { type: 'all' }
      expect(html.at_css('details.library-filters').has_attribute?('open')).to be(false)

      get library_items_path, params: { type: 'all', shelf: shelf.id }
      expect(html.at_css('details.library-filters').has_attribute?('open')).to be(true)
    end
  end

  describe 'sort' do
    let!(:beta) { create(:library_item, title: 'Beta', publishment_at: Date.new(1990, 1, 1)) }
    let!(:alfa) { create(:library_item, title: 'Alfa', publishment_at: Date.new(2020, 1, 1)) }

    it 'sorts by title' do
      get library_items_path, params: { type: 'all', sort: 'title' }

      expect(titles).to eq(%w[Alfa Beta])
    end

    it 'offers relevance only with a search text' do
      get library_items_path, params: { type: 'all' }
      expect(html.css('select#sort option').map { |option| option['value'] }).to eq(%w[newest title year])

      get library_items_path, params: { q: 'Alfa' }
      expect(html.css('select#sort option').map { |option| option['value'] }).to eq(%w[relevance newest title year])
    end
  end

  describe 'covers' do
    let!(:covered) { create(:library_item, title: 'Z okładką') }
    let!(:cover) { create(:library_scan, :cover, item: covered) }
    let!(:bare) { create(:library_item, title: 'Bez zdjęć') }

    it 'shows the card version of the cover' do
      get library_items_path, params: { type: 'all' }

      image = card_for('Z okładką').at_css('img')
      expect(image['src']).to eq(cover.image.card.url)
      expect(image['alt']).to eq('Okładka: Z okładką')
    end

    it 'shows a placeholder for a book without photos' do
      get library_items_path, params: { type: 'all' }

      expect(card_for('Bez zdjęć').css('img')).to be_empty
      expect(card_for('Bez zdjęć').at_css('.library-item-card__placeholder')).to be_present
    end

    it 'uses the first scan when the book has no cover' do
      other = create(:library_scan, item: bare, kind: :contents)

      get library_items_path, params: { type: 'all' }

      expect(card_for('Bez zdjęć').at_css('img')['src']).to eq(other.image.card.url)
    end

    it 'loads the scans of the whole page with one query' do
      create_list(:library_item, 4).each { |item| create(:library_scan, item: item) }
      queries = []
      counter = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('library_item_scans') }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { get library_items_path, params: { type: 'all' } }

      expect(queries.size).to eq(1)
    end
  end

  describe 'staff actions' do
    let!(:item) { create(:library_item, title: 'Książka') }

    it 'hides add, edit and delete from an ordinary member' do
      get library_items_path, params: { type: 'all' }

      expect(html.text).not_to include('Dodaj egzemplarz')
      expect(html.css('.library-item-card__actions')).to be_empty
    end

    it 'shows them to the librarian' do
      sign_in create(:user, :with_membership, :with_profile, :with_library_role)

      get library_items_path, params: { type: 'all' }

      expect(html.text).to include('Dodaj egzemplarz')
      expect(html.css('.library-item-card__actions a').size).to eq(2)
    end
  end

  describe 'access' do
    it 'needs a signed in member' do
      sign_out member

      get library_items_path, params: { type: 'all' }

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'sends a user without active membership to the root page without rendering the list' do
      sign_in create(:user)

      get library_items_path, params: { type: 'all' }

      expect(response).to redirect_to(root_path)
    end
  end
end
