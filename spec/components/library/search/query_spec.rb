# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Search::Query do
  def search(params = {})
    described_class.new(params).call.to_a
  end

  describe 'text' do
    let!(:mieguszowiecki) { create(:library_item, title: 'Mięguszowiecki Szczyt', item_id: 7001) }
    let!(:other) { create(:library_item, title: 'Technika lodowa', item_id: 7002) }

    it 'ignores Polish diacritics in both directions' do
      expect(search(q: 'Mieguszowiecki')).to eq([mieguszowiecki])
      expect(search(q: 'mięguszowiecki')).to eq([mieguszowiecki])
    end

    it 'matches a partial word (prefix)' do
      expect(search(q: 'Miegusz')).to eq([mieguszowiecki])
    end

    it 'tolerates a typo in the title' do
      expect(search(q: 'Techniak lodowa')).to eq([other])
    end

    it 'finds nothing for an unrelated word' do
      expect(search(q: 'zzzzqqq')).to be_empty
    end

    it 'finds each searchable field' do
      item = create(:library_item, title: 'Bez słów', item_id: 7010, original_title: 'Wordless Mountain',
                                   publisher: 'Wydawnictwo Pascal', countries: %w[Słowacja], disciplines: %w[skiturowy],
                                   description: 'Opis')
      item.authors << create(:library_author, name: 'Jan Kowalczyk')
      item.tags << create(:library_tag, name: 'Tatry')
      item.update_columns(region_id: create(:library_region, name: 'Karpaty').id)

      %w[Wordless Pascal Słowacja Slowacja skiturowy Kowalczyk Tatry Karpaty].each do |word|
        expect(search(q: word)).to include(item), "expected #{word} to find the item"
      end
    end

    it 'ranks a title match above a description match' do
      create(:library_item, title: 'Coś innego', description: 'Opowieść o Tatrach', item_id: 7020)
      titled = create(:library_item, title: 'Tatrach zimą', description: 'brak', item_id: 7021)

      expect(search(q: 'Tatrach').first).to eq(titled)
    end
  end

  describe 'library number' do
    let!(:numbered) { create(:library_item, item_id: 1234, title: 'Cztery cyfry') }

    it 'jumps to the item with that number' do
      create(:library_item, title: 'Rok 1234 w górach', item_id: 7030)

      expect(search(q: '1234')).to eq([numbered])
    end

    it 'falls back to text when no item has the number' do
      other = create(:library_item, title: 'Rok 999 w górach', item_id: 7031)

      expect(search(q: '999')).to eq([other])
    end
  end

  describe 'filters' do
    let!(:shelf) { create(:library_region, name: 'Alpy', countries: %w[Austria]) }
    let!(:guide) { create(:library_item, :guide, title: 'Alpy przewodnik', countries: %w[Austria], region_id: shelf.id, reading_room: true) }
    let!(:book) { create(:library_item, :book, title: 'Alpy książka', countries: %w[Polska]) }
    let!(:tag) { create(:library_tag, name: 'Alpy') }

    before { guide.tags << tag }

    it 'filters by type' do
      expect(search(type: 'guide')).to eq([guide])
    end

    it 'ignores an unknown type' do
      expect(search(type: 'nope')).to match_array([guide, book])
    end

    it 'filters by country, shelf, tag and reading room' do
      expect(search(country: 'Austria')).to eq([guide])
      expect(search(shelf: shelf.id)).to eq([guide])
      expect(search(tag: tag.id)).to eq([guide])
      expect(search(reading_room: '1')).to eq([guide])
      expect(search(reading_room: '0')).to eq([book])
    end

    it 'filters out lent-out books with available=1' do
      create(:library_item_reservation, item: book, back_at: nil)

      expect(search(available: '1')).to eq([guide])
    end

    it 'combines text and filters' do
      expect(search(q: 'Alpy', type: 'book')).to eq([book])
    end

    it 'reports the active filters' do
      query = described_class.new({ type: 'guide', country: 'Austria', available: '1' })

      expect(query.active_filters).to eq(type: 'guide', country: 'Austria', available: '1')
    end
  end

  describe 'sort' do
    let!(:old) { create(:library_item, title: 'Beta', publishment_at: Date.new(1990, 1, 1)) }
    let!(:recent) { create(:library_item, title: 'Alfa', publishment_at: Date.new(2020, 1, 1)) }
    let!(:undated) { create(:library_item, title: 'Gamma', publishment_at: nil) }

    it 'sorts by title' do
      expect(search(sort: 'title')).to eq([recent, old, undated])
    end

    it 'sorts by year with undated books last' do
      expect(search(sort: 'year')).to eq([recent, old, undated])
    end

    it 'uses relevance only with text' do
      expect(described_class.new({ sort: 'relevance' }).effective_sort).to eq('newest')
      expect(described_class.new({ q: 'a', sort: 'relevance' }).effective_sort).to eq('relevance')
    end
  end

  it 'paginates a text search' do
    create_list(:library_item, 3, title: 'Tatry')

    page = described_class.new({ q: 'Tatry' }).call.page(1).per(2)

    expect(page.to_a.size).to eq(2)
    expect(page.total_count).to eq(3)
  end
end
