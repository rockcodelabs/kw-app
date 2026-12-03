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
