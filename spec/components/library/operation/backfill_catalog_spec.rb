# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Operation::BackfillCatalog do
  subject(:operation) { described_class.new }

  let!(:poland_shelf) { create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska]) }
  let!(:slovakia_shelf) { create(:library_region, name: 'Słowacja i Czechy', shelf_number: 3, countries: %w[Słowacja Czechy]) }
  let!(:greece_shelf) { create(:library_region, name: 'Grecja', shelf_number: 6, countries: %w[Grecja Turcja]) }

  def guide(title, **attributes)
    create(:library_item, :guide, title: title, countries: [], **attributes)
  end

  let!(:tatry) { guide('Tatry Wysokie przewodnik taternicki, część I') }
  let!(:slovak) { guide('Vysoke Tatry horolezecky srievodca') }
  let!(:greek) { guide('Kalymnos Rock Climbing Guidebook') }
  let!(:unknown) { guide('Andy') }
  let!(:filled) { guide('Kalymnos Rock Climbing Guidebook', countries: %w[Turcja], disciplines: %w[trekkingowy]) }
  let!(:shelved) { guide('Skałki Rzędkowickie', region_id: slovakia_shelf.id) }
  let!(:book_to_guide) { create(:library_item, :book, title: 'Paklenica Climbing Guide', countries: []) }
  let!(:story) { create(:library_item, :book, title: 'Kukuczka. Opowieść', countries: []) }
  let!(:dated) { create(:library_item, :book, title: 'Alpine Techniques', edition_info: 'Seattle 2004', publishment_at: nil) }
  let!(:already_dated) { create(:library_item, :book, title: 'Inna', edition_info: 'Seattle 2004', publishment_at: Date.new(1999, 1, 1)) }

  describe 'dry run (default)' do
    it 'reports the changes and writes nothing' do
      result = nil
      expect { result = operation.call }.not_to(change { Library::ItemRecord.order(:id).map(&:attributes) })

      expect(result.success).to include(applied: false)
      expect(result.success[:by_field]).to include(doc_type: 1, publishment_at: 1)
      expect(result.success[:by_field][:countries]).to be >= 4
    end
  end

  describe 'apply' do
    before { operation.call(apply: true) }

    it 'guesses countries of guides from the title' do
      expect(tatry.reload.countries).to eq(%w[Polska Słowacja])
      expect(slovak.reload.countries).to eq(%w[Słowacja])
      expect(greek.reload.countries).to eq(%w[Grecja])
      expect(unknown.reload.countries).to eq([])
    end

    it 'puts a guide on the shelf of its countries, and on the Polska shelf when it spans shelves with Polska' do
      expect(greek.reload.region_id).to eq(greece_shelf.id)
      expect(slovak.reload.region_id).to eq(slovakia_shelf.id)
      expect(tatry.reload.region_id).to eq(poland_shelf.id)
      expect(unknown.reload.region_id).to be_nil
    end

    it 'never overwrites what is already set' do
      expect(filled.reload).to have_attributes(countries: %w[Turcja], disciplines: %w[trekkingowy])
      expect(shelved.reload.region_id).to eq(slovakia_shelf.id)
      expect(already_dated.reload.publishment_at).to eq(Date.new(1999, 1, 1))
    end

    it 'fills the guide types of guides' do
      expect(tatry.reload.disciplines).to eq(%w[wspinaczkowy])
    end

    it 'turns a book with guide words into a guide and fills it like a guide' do
      expect(book_to_guide.reload).to have_attributes(doc_type: 'guide', countries: %w[Chorwacja])
      expect(story.reload.doc_type).to eq('book')
    end

    it 'fills the year from the edition information' do
      expect(dated.reload.publishment_at).to eq(Date.new(2004, 1, 1))
    end

    it 'keeps updated_at and does not create or delete items' do
      expect(tatry.reload.updated_at).to be_within(1.second).of(tatry.created_at)
      expect(Library::ItemRecord.count).to eq(10)
    end

    it 'is idempotent' do
      expect(operation.call(apply: true).success).to include(changed: 0)
    end
  end

  it 'does not give shelves or countries to books that are not guides' do
    operation.call(apply: true)

    expect(story.reload).to have_attributes(countries: [], region_id: nil)
  end
end
