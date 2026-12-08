# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library item form (desktop)', type: :request do
  let(:librarian) { create(:user, :with_membership, :with_profile, :with_library_role) }
  let(:html) { Nokogiri::HTML(response.body) }
  let!(:shelf) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Czarnogóra]) }

  before { sign_in librarian }

  describe 'authorization' do
    let(:member) { create(:user, :with_membership, :with_profile) }
    let!(:item) { create(:library_item, title: 'Tatry') }

    before { sign_in member }

    it 'does not let an ordinary member change a book' do
      patch library_item_path(item.id), params: { item: { title: 'Zmieniony' } }

      expect(item.reload.title).to eq('Tatry')
    end

    it 'does not let an ordinary member create a book' do
      expect do
        post library_items_path, params: { item: { title: 'Nowa', item_id: 9001 } }
      end.not_to change(Library::ItemRecord, :count)
    end

    it 'does not let an ordinary member delete a book' do
      expect { delete library_item_path(item.id) }.not_to change(Library::ItemRecord, :count)
    end
  end

  describe 'GET edit' do
    let!(:item) { create(:library_item, :guide, title: 'Durmitor') }

    it 'has every catalog field' do
      get edit_library_item_path(item.id)

      %w[title original_title publisher edition_info countries region_id disciplines].each do |field|
        expect(html.css("[name='item[#{field}]'], [name='item[#{field}][]']")).not_to be_empty, "missing #{field}"
      end
      expect(html.css("[name='item[autors]']")).to be_empty
      expect(html.css("[name='item[region_id]'] option").map(&:text)).to include(shelf.label)
    end

    it 'links to the photo manager of the open round' do
      inventory = create(:library_inventory)
      create(:library_scan, :cover, item: item)

      get edit_library_item_path(item.id)

      expect(html.css('img.library-gallery-photo').size).to eq(1)
      expect(html.at_css("a[href='#{admin_inventory_item_scans_path(inventory, item.id)}']")).to be_present
    end

    it 'says where photos are added when no round is open' do
      get edit_library_item_path(item.id)

      expect(html.text).to include('Zdjęcia dodasz w otwartej inwentaryzacji')
    end
  end

  describe 'PATCH update' do
    let!(:item) { create(:library_item, :guide, title: 'Durmitor') }

    it 'saves the catalog fields' do
      patch library_item_path(item.id), params: { item: {
        original_title: 'Durmitor Guide', publisher: 'Explo', edition_info: 'Kraków 2020',
        countries: ['', 'Czarnogóra'], disciplines: ['', 'trekkingowy'], region_id: shelf.id
      } }

      item.reload
      expect(item).to have_attributes(original_title: 'Durmitor Guide', publisher: 'Explo',
                                      edition_info: 'Kraków 2020', countries: %w[Czarnogóra],
                                      disciplines: %w[trekkingowy], region_id: shelf.id)
    end

    it 'offers a blank year and clears the year when it is left blank' do
      item.update!(publishment_at: Date.new(2026, 1, 1))

      get edit_library_item_path(item.id)
      expect(html.css("select[name='item[publishment_at(1i)]'] option").first['value']).to eq('')

      patch library_item_path(item.id), params: { item: { 'publishment_at(1i)' => '', 'publishment_at(2i)' => '1', 'publishment_at(3i)' => '1' } }

      expect(item.reload.publishment_at).to be_nil
    end

    it 'saves a chosen year' do
      patch library_item_path(item.id), params: { item: { 'publishment_at(1i)' => '2005', 'publishment_at(2i)' => '1', 'publishment_at(3i)' => '1' } }

      expect(item.reload.publishment_at.year).to eq(2005)
    end

    it 'drops the shelf when the book is not a guide' do
      item.update_columns(region_id: shelf.id)

      patch library_item_path(item.id), params: { item: { doc_type: 'book', region_id: shelf.id } }

      expect(item.reload.region_id).to be_nil
    end

    it 'rejects a country outside the catalog' do
      patch library_item_path(item.id), params: { item: { countries: ['Atlantyda'] } }

      expect(response).to have_http_status(:ok)
      expect(item.reload.countries).to be_empty
    end
  end
end
