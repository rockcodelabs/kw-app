# frozen_string_literal: true

require 'rails_helper'

# Only the publication year path, which now goes through Library::Inventory::PublicationYear.
RSpec.describe Library::Inventory::Operation::SaveSuggestion do
  subject(:operation) { described_class.new }

  let(:inventory) { create(:library_inventory) }
  let(:item) { create(:library_item, publishment_at: Date.new(1990, 5, 1)) }

  it 'saves a typed year as the first day of that year' do
    result = operation.call(inventory: inventory, item: item, attributes: { year: '2021' })

    expect(result).to be_success
    expect(item.reload.publishment_at).to eq(Date.new(2021))
  end

  it 'keeps the stored date when the year is unchanged' do
    expect(operation.call(inventory: inventory, item: item, attributes: { year: '1990' })).to be_success

    expect(item.reload.publishment_at).to eq(Date.new(1990, 5, 1))
  end

  it 'clears the year with a blank value' do
    expect(operation.call(inventory: inventory, item: item, attributes: { year: '' })).to be_success

    expect(item.reload.publishment_at).to be_nil
  end

  it 'rejects an invalid year with the message and writes nothing' do
    result = operation.call(inventory: inventory, item: item, attributes: { title: 'Nowy tytuł', year: 'abc' })

    expect(result).to be_failure
    expect(result.failure).to eq(['Wpisz prawidłowy rok wydania.'])
    expect(item.reload.title).not_to eq('Nowy tytuł')
    expect(item.publishment_at).to eq(Date.new(1990, 5, 1))
  end

  describe 'shelf (region_id)' do
    let(:guide) { create(:library_item, :guide) }
    let(:region) { create(:library_region, name: 'Bałkany') }

    it 'puts a guide on the chosen shelf' do
      result = operation.call(inventory: inventory, item: guide, attributes: { title: 'Nowy', region_id: region.id.to_s })

      expect(result).to be_success
      expect(guide.reload.shelf).to eq(region)
    end

    it 'takes a guide off its shelf with a blank value' do
      guide.update_columns(region_id: region.id)

      expect(operation.call(inventory: inventory, item: guide, attributes: { region_id: '' })).to be_success

      expect(guide.reload.shelf).to be_nil
    end

    it 'leaves the shelf alone when the key is missing' do
      guide.update_columns(region_id: region.id)

      expect(operation.call(inventory: inventory, item: guide, attributes: { title: 'Nowy' })).to be_success

      expect(guide.reload.shelf).to eq(region)
    end

    it 'accepts a shelf together with a change of the type to guide' do
      book = create(:library_item, :book)

      result = operation.call(inventory: inventory, item: book, attributes: { doc_type: 'guide', region_id: region.id })

      expect(result).to be_success
      expect(book.reload).to have_attributes(doc_type: 'guide', region_id: region.id)
    end

    it 'refuses a shelf for a book, writing nothing' do
      book = create(:library_item, :book)

      result = operation.call(inventory: inventory, item: book, attributes: { title: 'Zmieniony', region_id: region.id })

      expect(result.failure).to eq(['Półkę ma tylko przewodnik.'])
      expect(book.reload.shelf).to be_nil
      expect(book.title).not_to eq('Zmieniony')
    end

    it 'refuses a shelf when the type is changed away from guide in the same save' do
      result = operation.call(inventory: inventory, item: guide, attributes: { doc_type: 'book', region_id: region.id })

      expect(result.failure).to eq(['Półkę ma tylko przewodnik.'])
      expect(guide.reload.doc_type).to eq('guide')
    end

    it 'accepts a blank shelf for a book (the form always sends the field)' do
      book = create(:library_item, :book)

      expect(operation.call(inventory: inventory, item: book, attributes: { title: 'Nowy', region_id: '' })).to be_success
    end

    it 'refuses an unknown shelf' do
      result = operation.call(inventory: inventory, item: guide, attributes: { region_id: 999_999 })

      expect(result.failure).to eq(['Wybierz półkę z listy.'])
    end

    it 'ignores the old free-text region attribute' do
      expect(operation.call(inventory: inventory, item: guide, attributes: { region: 'Tatry' })).to be_success

      expect(guide.reload.region_id).to be_nil
    end
  end

  it 'does not touch the year when it is not in the attributes' do
    expect(operation.call(inventory: inventory, item: item, attributes: { title: 'Nowy tytuł' })).to be_success

    expect(item.reload.publishment_at).to eq(Date.new(1990, 5, 1))
  end

  it 'refuses a closed round' do
    inventory.update!(state: :closed, closed_at: Time.current)

    expect(operation.call(inventory: inventory, item: item, attributes: { year: '2021' })).to eq(Dry::Monads::Failure(:closed))
  end
end
