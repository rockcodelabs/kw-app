# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library member show page', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }
  let(:html) { Nokogiri::HTML(response.body) }

  before { sign_in member }

  # The value cell of a row of the facts table, nil when the row is not there.
  def fact(label, doc = html)
    doc.css('table.library-facts tr').find { |row| row.at_css('th').text.strip == label }&.at_css('td')
  end

  def legacy_image(name)
    double("legacy #{name}", path: "library/attachments/1/#{name}", url: "/legacy/#{name}", blank?: false,
                             thumb: double('thumb', blank?: false, url: "/legacy/thumb-#{name}"))
  end

  def legacy_pdf(name)
    double("legacy #{name}", path: "library/attachments/1/#{name}", url: "/legacy/#{name}",
                             file: double('file', path: "library/attachments/1/#{name}"))
  end

  describe 'facts table' do
    it 'shows the number, authors, year and the icons with their names' do
      item = create(:library_item, :guide, item_id: 620, publishment_at: Date.new(2022, 1, 1), reading_room: true)
      item.authors << create(:library_author, name: 'Piola Michel')

      get ksiazka_path(item.slug)

      expect(fact('Numer').text).to eq('#620')
      expect(fact('Autorzy').text).to include('Piola Michel')
      expect(fact('Rok wydania').text).to eq('2022')
      names = html.css('.library-show-badges .library-badge').map { |badge| badge.text.strip }
      expect(names).to eq(['Przewodnik', 'Dostępna w klubie', 'Tylko w czytelni'])
    end
  end

  describe 'availability, tags and shelf' do
    it 'shows availability' do
      item = create(:library_item)
      get ksiazka_path(item.slug)
      expect(html.text).to include('Dostępna w klubie')

      create(:library_item_reservation, item: item, back_at: nil)
      get ksiazka_path(item.slug)
      expect(Nokogiri::HTML(response.body).text).to include('Wypożyczona')
    end

    it 'links tags and the shelf to the filtered list' do
      shelf = create(:library_region, name: 'Bałkany', shelf_number: 4)
      item = create(:library_item, :guide, region_id: shelf.id)
      tag = create(:library_tag, name: 'Trekking')
      item.tags << tag

      get ksiazka_path(item.slug)

      expect(html.at_css('a.library-tag')['href']).to eq(library_items_path(tag: tag.id, type: 'all'))
      expect(html.at_css("a[href='#{library_items_path(shelf: shelf.id, type: 'all')}']").text).to include('Bałkany')
    end

    it 'has no tags row for a book without tags' do
      item = create(:library_item)

      get ksiazka_path(item.slug)

      expect(fact('Tagi')).to be_nil
    end
  end

  describe 'catalog fields' do
    it 'shows the original title, publisher, edition and guide types' do
      item = create(:library_item, :guide, original_title: 'High Tatras', publisher: 'Explo',
                                           edition_info: 'Kraków 2020', disciplines: %w[trekkingowy skiturowy])

      get ksiazka_path(item.slug)

      expect(html.at_css('.library-show-original').text).to eq('High Tatras')
      expect(fact('Wydawnictwo').text).to eq('Explo')
      expect(fact('Wydanie').text).to eq('Kraków 2020')
      expect(fact('Rodzaj przewodnika').text).to eq('trekkingowy, skiturowy')
    end

    it 'hides the rows of empty fields' do
      item = create(:library_item)

      get ksiazka_path(item.slug)

      expect(%w[Wydawnictwo Wydanie Rodzaj\ przewodnika Rok\ wydania Autorzy Tagi Kraj Półka].map { |label| fact(label) }).to all(be_nil)
    end
  end

  describe 'country' do
    it 'shows each country with its flag and name' do
      item = create(:library_item, countries: %w[Polska Słowacja])

      get ksiazka_path(item.slug)

      countries = html.css('.library-country')
      expect(countries.map { |country| country.text.strip }).to eq(%w[Polska Słowacja])
      expect(countries.map { |country| country.at_css('span.flag-icon')['class'].split })
        .to match_array([include('flag-icon-pl'), include('flag-icon-sk')])
      expect(fact('Kraj')).to be_present
    end

    it 'shows the name without a flag for a legacy country' do
      item = create(:library_item)
      item.update_columns(countries: %w[Atlantyda])

      get ksiazka_path(item.slug)

      country = html.at_css('.library-country')
      expect(country.text.strip).to eq('Atlantyda')
      expect(country.css('span.flag-icon')).to be_empty
    end

    it 'has no country row for a book without a country' do
      item = create(:library_item, countries: [])

      get ksiazka_path(item.slug)

      expect(html.css('.library-country')).to be_empty
      expect(fact('Kraj')).to be_nil
    end
  end

  describe 'shelf' do
    it 'shows the shelf of a guide with its number and name' do
      region = create(:library_region, name: 'Bałkany', shelf_number: 4)
      item = create(:library_item, :guide, shelf: region)

      get ksiazka_path(item.slug)

      expect(fact('Półka').text.squish).to eq('4 · Bałkany')
    end

    it 'has no shelf row for a guide without a shelf, or for a book' do
      guide = create(:library_item, :guide)
      book = create(:library_item, :book)

      [guide, book].each do |item|
        get ksiazka_path(item.slug)

        expect(fact('Półka')).to be_nil
      end
    end
  end

  describe 'photo gallery' do
    let(:item) { create(:library_item, title: 'Tatry Wysokie') }

    it 'shows no gallery for a book without scans' do
      get ksiazka_path(item.slug)

      expect(response).to have_http_status(:ok)
      expect(html.css('.library-gallery')).to be_empty
    end

    it 'shows every scan with its label, the cover first, each opening the full image in a reveal' do
      map = create(:library_scan, item: item, kind: :map, position: 1)
      contents = create(:library_scan, item: item, kind: :contents, position: 2)
      cover = create(:library_scan, :cover, item: item, position: 3)

      get ksiazka_path(item.slug)

      figures = html.css('.library-gallery figure')
      expect(figures.map { |figure| figure.at_css('figcaption').text.strip }).to eq(['Okładka', 'Mapa', 'Spis treści'])
      expect(figures.map { |figure| figure.at_css('img')['src'] })
        .to eq([cover, map, contents].map { |scan| scan.image.card.url })

      [cover, map, contents].each do |scan|
        thumb = html.at_css("img[data-toggle='library-scan-#{scan.id}']")
        expect(thumb['alt']).to eq("#{scan.kind_label}: Tatry Wysokie")
        reveal = html.at_css("div#library-scan-#{scan.id}[data-reveal]")
        expect(reveal.at_css('img')['src']).to eq(scan.image.url)
        expect(reveal.at_css('button[data-close]')['aria-label']).to eq('Zamknij')
      end
    end

    it 'shows the scans of every visitor who is a member, not only staff' do
      create(:library_scan, :cover, item: item)

      get ksiazka_path(item.slug)

      expect(member.roles).not_to include('library')
      expect(html.css('.library-gallery figure').size).to eq(1)
    end
  end

  describe 'legacy attachments' do
    let(:item) { create(:library_item) }

    before do
      allow_any_instance_of(Library::ItemRecord)
        .to receive(:attachments).and_return([legacy_image('stara.jpg'), legacy_pdf('opis.pdf')])
    end

    it 'still shows legacy images and files when the book has no scans' do
      get ksiazka_path(item.slug)

      expect(html.css('.library-gallery')).to be_empty
      expect(html.at_css("img[src='/legacy/thumb-stara.jpg']")).to be_present
      expect(html.at_css("a[href='/legacy/opis.pdf']")).to be_present
    end

    it 'hides the legacy images once the book has scans, but keeps the files' do
      create(:library_scan, :cover, item: item)

      get ksiazka_path(item.slug)

      expect(html.css('.library-gallery figure').size).to eq(1)
      expect(html.at_css("img[src='/legacy/thumb-stara.jpg']")).to be_nil
      expect(html.at_css("a[href='/legacy/opis.pdf']")).to be_present
    end
  end
end
