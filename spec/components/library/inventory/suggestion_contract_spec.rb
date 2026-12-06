# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::SuggestionContract do
  subject(:contract) { described_class.new(tag_ids: [7, 12], region_names: %w[Tatry Bałkany]) }

  let(:suggestion) do
    {
      'title' => 'Tatry', 'original_title' => 'Tatras', 'publisher' => 'Publisher',
      'edition_info' => 'Second edition', 'doc_type' => 'guide', 'region' => 'Tatry',
      'description' => 'A climbing guide', 'notes' => 'Check the edition', 'year' => 2020,
      'authors' => ['Anna Kowalska'], 'disciplines' => ['wspinaczkowy'],
      'countries' => %w[Polska Słowacja], 'tag_ids' => [12]
    }
  end

  it 'accepts a complete suggestion with JSON object keys' do
    expect(contract.call(suggestion)).to be_success
  end

  it 'accepts null scalar values and empty arrays' do
    input = suggestion.transform_values { |value| value.is_a?(Array) ? [] : nil }

    expect(contract.call(input)).to be_success
  end

  it 'requires every field, including nullable fields' do
    expect(contract.call({}).errors.to_h.keys).to match_array(suggestion.keys.map(&:to_sym))
  end

  it 'rejects fields outside the structured output' do
    expect(contract.call(suggestion.merge('item_id' => 123)).errors.to_h).to have_key(:item_id)
  end

  {
    title: 123, year: '2020', authors: 'Anna Kowalska', disciplines: [123],
    countries: nil, tag_ids: ['12']
  }.each do |field, value|
    it "rejects an invalid type for #{field}" do
      result = contract.call(suggestion.merge(field.to_s => value))

      expect(result.errors.to_h).to have_key(field)
    end
  end

  it 'rejects document types and catalog values outside the allowed lists' do
    result = contract.call(suggestion.merge(
      'doc_type' => 'map', 'disciplines' => %w[wspinaczkowy climbing], 'countries' => %w[Polska PL]
    ))

    expect(result.errors.to_h.keys).to contain_exactly(:doc_type, :disciplines, :countries)
  end

  it 'rejects tag IDs outside the injected list' do
    result = contract.call(suggestion.merge('tag_ids' => [12, 99]))

    expect(result.errors.to_h.keys).to contain_exactly(:tag_ids)
  end

  describe 'region (the shelf)' do
    it 'accepts a shelf name from the injected list and null' do
      expect(contract.call(suggestion.merge('region' => 'Bałkany'))).to be_success
      expect(contract.call(suggestion.merge('region' => nil))).to be_success
    end

    it 'rejects a name that is not a shelf, whatever the case' do
      %w[Alpy bałkany].each do |name|
        result = contract.call(suggestion.merge('region' => name))

        expect(result.errors.to_h.keys).to contain_exactly(:region)
      end
    end

    it 'accepts no region at all when there are no shelves, and rejects any name' do
      empty = described_class.new(tag_ids: [7, 12])

      expect(empty.call(suggestion.merge('region' => nil))).to be_success
      expect(empty.call(suggestion.merge('region' => 'Tatry')).errors.to_h.keys).to contain_exactly(:region)
    end
  end
end
