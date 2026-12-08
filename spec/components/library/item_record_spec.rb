# frozen_string_literal: true

require 'rails_helper'

# Baseline (characterization) spec: pins the behaviour of the library item model
# as it is today, so the inventory migration and model changes can be done safely.
RSpec.describe Library::ItemRecord, type: :model do
  describe 'associations' do
    it { is_expected.to have_many(:item_authors) }
    it { is_expected.to have_many(:authors).through(:item_authors) }
    it { is_expected.to have_many(:library_item_reservations) }
    it { is_expected.to have_many(:library_reservators).through(:library_item_reservations) }
    it { is_expected.to have_many(:item_tags) }
    it { is_expected.to have_many(:tags).through(:item_tags) }
  end

  describe 'factory' do
    it 'creates a valid record' do
      expect(create(:library_item)).to be_persisted
    end
  end

  describe 'label columns' do
    it 'no longer defines a label state enum or a print queue scope' do
      expect(described_class).not_to respond_to(:label_statuses)
      expect(described_class).not_to respond_to(:awaiting_print)
      expect(create(:library_item)).not_to respond_to(:label_needed?)
    end
  end

  describe 'doc_type' do
    it 'defines book, magazine and guide' do
      expect(described_class.doc_types).to eq('book' => 0, 'magazine' => 1, 'guide' => 2)
    end

    it 'is a guide for the guide trait' do
      expect(create(:library_item, :guide)).to be_guide
    end
  end

  describe 'slug' do
    it 'is generated from the title' do
      item = create(:library_item, title: 'Tatry Wysokie')

      expect(item.slug).to eq('tatry-wysokie')
    end

    it 'stays unique for items with the same title' do
      first = create(:library_item, title: 'Tatry Wysokie')
      second = create(:library_item, title: 'Tatry Wysokie')

      expect(second.slug).not_to eq(first.slug)
    end

    it 'finds the record by slug' do
      item = create(:library_item, title: 'Dolomity')

      expect(described_class.friendly.find('dolomity')).to eq(item)
    end
  end

  describe '#item_id (library number)' do
    it 'is not unique today, duplicates are allowed' do
      create(:library_item, item_id: 302)

      expect(build(:library_item, item_id: 302)).to be_valid
    end
  end

  describe '#on_place?' do
    let(:item) { create(:library_item) }

    it 'is true when there are no reservations' do
      expect(item).to be_on_place
    end

    it 'is false when a reservation is still open' do
      create(:library_item_reservation, item: item, back_at: nil)

      expect(item).not_to be_on_place
    end

    it 'is true when every reservation was returned' do
      create(:library_item_reservation, item: item, back_at: Date.current)

      expect(item).to be_on_place
    end
  end

  describe '#authors_names=' do
    it 'assigns authors by ids' do
      author = create(:library_author)
      item = create(:library_item)

      item.authors_names = [author.id]
      item.save!

      expect(item.reload.authors).to contain_exactly(author)
    end
  end

  describe 'tags' do
    it 'links tags through item_tags' do
      tag = create(:library_tag)
      item = create(:library_item)

      item.tags << tag

      expect(item.reload.tags).to contain_exactly(tag)
    end
  end

  describe 'new associations' do
    it { is_expected.to have_many(:scans) }
    it { is_expected.to have_many(:inventory_checks) }

    it 'returns scans ordered by position' do
      item = create(:library_item)
      second = create(:library_scan, item: item, position: 2)
      first = create(:library_scan, item: item, position: 1)

      expect(item.scans).to eq([first, second])
    end

    it 'deletes scans and checks together with the item' do
      item = create(:library_item)
      create(:library_scan, item: item)
      create(:library_inventory_check, item: item)

      expect { item.destroy }
        .to change(Library::ScanRecord, :count).by(-1)
        .and change(Library::InventoryCheckRecord, :count).by(-1)
    end
  end

  describe 'catalog defaults' do
    subject(:item) { described_class.new }

    it { expect(item.disciplines).to eq([]) }
    it { expect(item.countries).to eq([]) }
    it { expect(item.reading_room).to be(false) }
  end

  describe 'validations' do
    it 'requires a title' do
      item = build(:library_item, title: nil)

      expect(item).not_to be_valid
      expect(item.errors[:title]).to be_present
    end

    it 'accepts disciplines and countries from the catalog' do
      item = build(:library_item, :guide, disciplines: %w[wspinaczkowy skiturowy], countries: %w[Polska Słowacja])

      expect(item).to be_valid
    end

    it 'rejects a discipline outside the catalog' do
      item = build(:library_item, disciplines: ['wspinaczkowy', 'curling'])

      expect(item).not_to be_valid
      expect(item.errors[:disciplines].first).to include('curling')
    end

    it 'rejects a country outside the catalog' do
      item = build(:library_item, countries: ['Spain'])

      expect(item).not_to be_valid
      expect(item.errors[:countries].first).to include('Spain')
    end

    it 'drops blank values submitted by multi-selects' do
      item = build(:library_item, disciplines: ['', 'skiturowy'], countries: [''])

      expect(item).to be_valid
      expect(item.disciplines).to eq(['skiturowy'])
      expect(item.countries).to eq([])
    end

    it 'persists the arrays' do
      item = create(:library_item, disciplines: %w[trekkingowy], countries: %w[Nepal])

      expect(item.reload).to have_attributes(disciplines: %w[trekkingowy], countries: %w[Nepal])
    end
  end

  describe '.duplicated_numbers' do
    it 'returns every item that shares its number with another item' do
      first = create(:library_item, item_id: 302)
      second = create(:library_item, item_id: 302)
      create(:library_item, item_id: 303)

      expect(described_class.duplicated_numbers).to contain_exactly(first, second)
    end

    it 'ignores items without a number' do
      create_list(:library_item, 2, item_id: nil)

      expect(described_class.duplicated_numbers).to be_empty
    end

    it 'is empty when every number is unique' do
      create(:library_item, item_id: 1)
      create(:library_item, item_id: 2)

      expect(described_class.duplicated_numbers).to be_empty
    end
  end

  describe '.next_number' do
    it 'is 1 when the library is empty' do
      expect(described_class.next_number).to eq(1)
    end

    it 'is the highest number plus one' do
      create(:library_item, item_id: 10)
      create(:library_item, item_id: 1134)

      expect(described_class.next_number).to eq(1135)
    end
  end

  describe '.with_country' do
    it 'returns the books that have the country, also when they have several' do
      poland = create(:library_item, countries: %w[Polska])
      both = create(:library_item, countries: %w[Słowacja Polska])
      create(:library_item, countries: %w[Słowacja])
      create(:library_item, countries: [])

      expect(described_class.with_country('Polska')).to contain_exactly(poland, both)
    end

    it 'matches the whole name, not a part of another name' do
      create(:library_item, countries: %w[Czechy])

      expect(described_class.with_country('Czech')).to be_empty
    end

    it 'is available to Ransack as with_country, and a blank value does not filter' do
      poland = create(:library_item, countries: %w[Polska])
      other = create(:library_item, countries: %w[Nepal])

      expect(described_class.ransack(with_country: 'Polska').result).to contain_exactly(poland)
      expect(described_class.ransack(with_country: '').result).to contain_exactly(poland, other)
    end
  end

  describe '#shelf' do
    it 'is optional' do
      expect(create(:library_item).shelf).to be_nil
    end

    it 'can be set when a guide is created' do
      region = create(:library_region)

      item = build(:library_item, :guide, shelf: region)

      expect(item).to be_valid
    end

    it 'is refused on a new book or magazine' do
      region = create(:library_region)

      %i[book magazine].each do |type|
        item = build(:library_item, type, shelf: region)

        expect(item).not_to be_valid
        expect(item.errors[:base]).to eq(['Półkę ma tylko przewodnik'])
      end
    end

    it 'is refused on a new guide when the shelf does not exist' do
      item = build(:library_item, :guide, region_id: 999_999)

      expect(item).not_to be_valid
      expect(item.errors[:base]).to eq(['Wybierz półkę z listy'])
    end

    it 'does not block editing an existing item whose type changes (the rule is for new items only)' do
      region = create(:library_region)
      item = create(:library_item, :guide, shelf: region)

      expect(item.update(doc_type: :book)).to be(true)
    end

    it 'is stored in region_id and read back through the association' do
      region = create(:library_region)
      item = create(:library_item, :guide, shelf: region)

      expect(item.reload.shelf).to eq(region)
      expect(item.region_id).to eq(region.id)
    end

    it 'no longer has the old free-text region attribute' do
      expect(described_class.column_names).not_to include('region')
      expect(described_class.new).not_to respond_to(:region)
    end
  end

  describe '.with_region' do
    it 'works through Ransack for a shelf whose id Ransack would read as a boolean (1 and "1")' do
      shelf = create(:library_region, id: 1)
      on_shelf = create(:library_item, :guide, shelf: shelf)
      create(:library_item, :guide)

      expect(described_class.ransack(with_region: 1).result).to contain_exactly(on_shelf)
      expect(described_class.ransack(with_region: '1').result).to contain_exactly(on_shelf)
    end
    it 'returns the items on the shelf only' do
      shelf = create(:library_region)
      on_shelf = create(:library_item, :guide, shelf: shelf)
      create(:library_item, :guide, shelf: create(:library_region))
      create(:library_item, :guide)

      expect(described_class.with_region(shelf.id)).to contain_exactly(on_shelf)
    end

    it 'is available to Ransack, and a blank value does not filter' do
      shelf = create(:library_region)
      on_shelf = create(:library_item, :guide, shelf: shelf)
      other = create(:library_item, :guide)

      expect(described_class.ransack(with_region: shelf.id).result).to contain_exactly(on_shelf)
      expect(described_class.ransack(with_region: '').result).to contain_exactly(on_shelf, other)
    end
  end

  describe '.region_options' do
    it 'is empty when there are no shelves' do
      create(:library_item, :guide)

      expect(described_class.region_options).to eq([])
    end

    it 'lists all the shelves, also the empty ones, with the number of items, in shelf order' do
      second = create(:library_region, shelf_number: 9)
      first = create(:library_region, shelf_number: 2)
      empty = create(:library_region, shelf_number: 5)
      create_list(:library_item, 2, :guide, shelf: second)
      create(:library_item, :guide, shelf: first)

      expect(described_class.region_options).to eq([[first, 1], [empty, 0], [second, 2]])
    end
  end

  describe '.country_options' do
    it 'is empty when no book has a country' do
      create(:library_item)

      expect(described_class.country_options).to eq([])
    end

    it 'lists only the countries in use with the number of books, in catalog order' do
      create(:library_item, countries: %w[Nepal Polska])
      create(:library_item, countries: %w[Polska])
      create(:library_item, countries: %w[Austria])

      expect(described_class.country_options).to eq([['Polska', 2], ['Austria', 1], ['Nepal', 1]])
    end

    it 'counts a book once even when a country is repeated, and skips names outside the catalog' do
      create(:library_item).update_columns(countries: %w[Peru Peru Atlantyda])

      expect(described_class.country_options).to eq([['Peru', 1]])
    end
  end

  describe '#cover_scan' do
    let(:item) { create(:library_item) }

    it 'is nil without scans' do
      expect(item.cover_scan).to be_nil
    end

    it 'prefers the cover over scans that come earlier' do
      create(:library_scan, item: item, kind: :contents, position: 1)
      cover = create(:library_scan, :cover, item: item, position: 2)

      expect(item.cover_scan).to eq(cover)
    end

    it 'falls back to the first scan when there is no cover' do
      second = create(:library_scan, item: item, kind: :map, position: 2)
      first = create(:library_scan, item: item, kind: :contents, position: 1)

      expect(item.cover_scan).to eq(first)
      expect(second).to be_persisted
    end

    it 'does not query again when the scans are preloaded' do
      create(:library_scan, :cover, item: item)
      loaded = described_class.includes(:scans).find(item.id)
      queries = []
      counter = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { loaded.cover_scan }

      expect(queries).to be_empty
    end
  end

  describe '#gallery_scans' do
    let(:item) { create(:library_item) }

    it 'is empty without scans' do
      expect(item.gallery_scans).to eq([])
    end

    it 'puts the cover first and keeps the other scans in their order' do
      map = create(:library_scan, item: item, kind: :map, position: 1)
      contents = create(:library_scan, item: item, kind: :contents, position: 2)
      cover = create(:library_scan, :cover, item: item, position: 3)

      expect(item.gallery_scans).to eq([cover, map, contents])
    end

    it 'works on preloaded scans without another query' do
      create(:library_scan, :cover, item: item)
      loaded = described_class.includes(:scans).find(item.id)
      queries = []
      counter = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }

      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { loaded.gallery_scans }

      expect(queries).to be_empty
    end
  end

  describe '#cover_image' do
    let(:item) { create(:library_item) }

    def legacy_file(path, thumb_url: "/legacy/thumb-#{File.basename(path)}")
      instance_double(
        Library::AttachmentUploader,
        path: path, url: "/legacy/#{File.basename(path)}",
        thumb: instance_double(Library::AttachmentUploader, url: thumb_url)
      )
    end

    it 'is nil without scans and attachments' do
      expect(item.cover_image).to be_nil
    end

    it 'uses the card version as the small image and the original as the full image of the cover scan' do
      cover = create(:library_scan, :cover, item: item)

      expect(item.cover_image).to have_attributes(small_url: cover.image.card.url, full_url: cover.image.url)
      expect(item.cover_image.small_url).to be_present
    end

    it 'falls back to the first scan when there is no cover' do
      first = create(:library_scan, item: item, kind: :contents, position: 1)

      expect(item.cover_image.full_url).to eq(first.image.url)
    end

    it 'falls back to the first legacy image, skipping files that are not images' do
      allow(item).to receive(:attachments).and_return([legacy_file('library/attachments/1/regulamin.pdf'),
                                                       legacy_file('library/attachments/1/okladka.JPG')])

      expect(item.cover_image).to have_attributes(small_url: '/legacy/thumb-okladka.JPG', full_url: '/legacy/okladka.JPG')
    end

    it 'ignores a legacy image that has no thumbnail' do
      allow(item).to receive(:attachments).and_return([legacy_file('library/attachments/1/okladka.jpg', thumb_url: nil)])

      expect(item.cover_image).to be_nil
    end

    it 'prefers a scan over legacy images' do
      scan = create(:library_scan, item: item)
      allow(item).to receive(:attachments).and_return([legacy_file('library/attachments/1/okladka.jpg')])

      expect(item.cover_image.full_url).to eq(scan.image.url)
    end
  end

  describe '.frequent_countries' do
    let(:defaults) { %w[Polska Słowacja Czechy Austria Niemcy Szwajcaria Włochy Francja Hiszpania Słowenia] }

    it 'returns the default countries for an empty library' do
      expect(described_class.frequent_countries).to eq(defaults)
    end

    it 'puts the most used countries first and pads with the defaults in their order' do
      create(:library_item, countries: %w[Nepal Peru])
      create(:library_item, countries: %w[Nepal Austria])
      create(:library_item, countries: %w[Nepal Peru Polska])

      expect(described_class.frequent_countries)
        .to eq(%w[Nepal Peru Polska Austria Słowacja Czechy Niemcy Szwajcaria Włochy Francja])
    end

    it 'breaks ties in catalog order' do
      create(:library_item, countries: %w[Peru Nepal])
      create(:library_item, countries: %w[Meksyk Kenia])

      expect(described_class.frequent_countries.first(4)).to eq(%w[Kenia Nepal Peru Meksyk])
    end

    it 'counts books, not repeated entries' do
      create(:library_item).update_columns(countries: %w[Peru Peru Peru])
      create(:library_item, countries: %w[Nepal])
      create(:library_item, countries: %w[Nepal])

      expect(described_class.frequent_countries.first(2)).to eq(%w[Nepal Peru])
    end

    it 'skips duplicates and names outside the catalog' do
      create(:library_item).update_columns(countries: %w[Atlantyda Polska])
      create(:library_item).update_columns(countries: %w[Atlantyda])
      create(:library_item).update_columns(countries: %w[Atlantyda])

      result = described_class.frequent_countries

      expect(result).not_to include('Atlantyda')
      expect(result).to eq(defaults)
      expect(result.uniq).to eq(result)
    end

    it 'always returns exactly the limit' do
      create(:library_item, countries: %w[Nepal Peru Kenia])

      expect(described_class.frequent_countries.size).to eq(10)
      expect(described_class.frequent_countries(3)).to eq(%w[Kenia Nepal Peru])
      expect(described_class.frequent_countries(1)).to eq(%w[Kenia])
      expect(described_class.frequent_countries(12).size).to eq(12)
      expect(described_class.frequent_countries(12).uniq.size).to eq(12)
      expect(described_class.frequent_countries(12) - Library::Catalog::COUNTRIES).to be_empty
    end
  end
end
