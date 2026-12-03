# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::Operation::UpdateLabel do
  subject(:operation) { described_class.new }

  let(:item) { create(:library_item) }

  it 'defaults a book to an unknown label without a flag request' do
    expect(item).to be_label_unknown
    expect(item.flag_needed).to be(false)
  end

  it 'records that the book has a label' do
    expect(operation.call(item: item, label_status: 'present')).to be_success
    expect(item.reload).to be_label_present
  end

  it 'records that a label is needed and a flag is requested' do
    operation.call(item: item, label_status: 'needed', flag_needed: '1')

    expect(item.reload).to be_label_needed
    expect(item.flag_needed).to be(true)
  end

  it 'leaves the flag request unchanged when it is not submitted' do
    item.update_columns(flag_needed: true)

    operation.call(item: item, label_status: 'present')

    expect(item.reload.flag_needed).to be(true)
  end

  it 'clears the flag request with an explicit false value' do
    item.update_columns(flag_needed: true)

    operation.call(item: item, flag_needed: '0')

    expect(item.reload.flag_needed).to be(false)
  end

  it 'marks the label printed: stamps the time and turns the status to present' do
    item.update_columns(label_status: :needed, flag_needed: true)

    operation.call(item: item, printed: 'label')

    expect(item.reload).to be_label_present
    expect(item.label_printed_at).to be_within(5.seconds).of(Time.current)
    expect(item.flag_needed).to be(true)
  end

  it 'marks the flag printed without touching the label state' do
    item.update_columns(label_status: :needed, flag_needed: true)

    operation.call(item: item, printed: 'flag')

    expect(item.reload).to be_label_needed
    expect(item.flag_needed).to be(false)
    expect(item.label_printed_at).to be_nil
  end

  it 'rejects an unknown label status without writing anything' do
    expect(operation.call(item: item, label_status: 'lost', flag_needed: '1').failure).to eq(:invalid_label_status)
    expect(item.reload).to be_label_unknown
    expect(item.flag_needed).to be(false)
  end

  it 'rejects an unknown printed kind' do
    expect(operation.call(item: item, printed: 'poster').failure).to eq(:invalid_printed)
  end

  it 'adds a catalog country to the book without duplicating it' do
    item.update_columns(countries: ['Polska'])

    operation.call(item: item, country: 'Słowacja')
    operation.call(item: item, country: 'Polska')

    expect(item.reload.countries).to eq(%w[Polska Słowacja])
  end

  it 'adds several countries given as an Array, ignoring blanks and duplicates' do
    item.update_columns(countries: ['Polska'])

    expect(operation.call(item: item, country: ['', 'Słowacja', 'Czechy', 'Słowacja', 'Polska'])).to be_success

    expect(item.reload.countries).to eq(%w[Polska Słowacja Czechy])
  end

  it 'treats a blank country or an Array of blanks as nothing chosen' do
    expect(operation.call(item: item, country: [''], label_status: 'needed')).to be_success
    expect(operation.call(item: item, country: '')).to be_success
    expect(item.reload.countries).to eq([])
  end

  it 'rejects an Array with one unknown country without writing anything' do
    item.update_columns(countries: ['Polska'])

    result = operation.call(item: item, country: %w[Słowacja Atlantyda], label_status: 'needed', flag_needed: '1')

    expect(result.failure).to eq(:invalid_country)
    item.reload
    expect(item.countries).to eq(['Polska'])
    expect(item).to be_label_unknown
    expect(item.flag_needed).to be(false)
  end

  describe 'require_country' do
    it 'fails when a flag is requested and the book still has no country' do
      result = operation.call(item: item, flag_needed: '1', country: [''], require_country: true)

      expect(result.failure).to eq(:country_required)
      expect(item.reload.flag_needed).to be(false)
    end

    it 'passes with a country chosen now or already on the book' do
      expect(operation.call(item: item, flag_needed: '1', country: %w[Nepal], require_country: true)).to be_success
      expect(item.reload.countries).to eq(%w[Nepal])
      expect(operation.call(item: item, flag_needed: '1', require_country: true)).to be_success
    end

    it 'does not apply when the flag is not being requested' do
      expect(operation.call(item: item, label_status: 'present', require_country: true)).to be_success
      expect(operation.call(item: item, flag_needed: '0', require_country: true)).to be_success
      expect(operation.call(item: item, printed: 'flag', flag_needed: '1', require_country: true)).to be_success
    end

    it 'is off by default' do
      expect(operation.call(item: item, flag_needed: '1')).to be_success
      expect(item.reload.flag_needed).to be(true)
    end
  end

  it 'rejects a country outside the catalog without writing anything' do
    expect(operation.call(item: item, country: 'Atlantyda', flag_needed: '1').failure).to eq(:invalid_country)
    expect(item.reload.countries).to eq([])
    expect(item.flag_needed).to be(false)
  end

  it 'saves legacy items whose catalog data would fail validation' do
    item.update_columns(countries: ['Atlantyda'])

    expect(operation.call(item: item, label_status: 'needed')).to be_success
    expect(item.reload).to be_label_needed
  end

  describe 'Library::ItemRecord.awaiting_print' do
    it 'returns books that need a label or a flag only' do
      needs_label = create(:library_item)
      needs_flag = create(:library_item)
      create(:library_item)
      create(:library_item).update_columns(label_status: :present)
      needs_label.update_columns(label_status: :needed)
      needs_flag.update_columns(flag_needed: true)

      expect(Library::ItemRecord.awaiting_print).to contain_exactly(needs_label, needs_flag)
    end
  end
end
