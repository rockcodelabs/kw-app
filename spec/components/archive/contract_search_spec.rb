# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::ContractSearch do
  let(:acme) { create(:settlement_contractor, name: 'ACME Sp. z o.o.') }
  let(:urzad) { create(:settlement_contractor, name: 'Urząd Miasta Leszno') }
  let!(:szkolenie) do
    create(:settlement_contract, title: 'Szkolenie wspinaczkowe', contractor: acme, document_number: 'FV/12/2026',
                                 internal_number: 12, period_date: Date.new(2026, 1, 1))
  end
  let!(:dotacja) do
    create(:settlement_contract, title: 'Dotacja na obóz', contractor: urzad, document_number: 'UM/5',
                                 internal_number: 120, period_date: Date.new(2025, 1, 1))
  end
  let!(:other) do
    create(:settlement_contract, title: 'Zakup sprzętu', contractor: acme, internal_number: 7,
                                 period_date: Date.new(2026, 1, 1))
  end

  def search(query, scope = Settlement::ContractRecord.all)
    described_class.new(scope).call(query).to_a
  end

  it 'finds by a word of the title, ignoring case and diacritics' do
    expect(search('WSPINACZKOWE')).to eq([szkolenie])
    expect(search('obóz')).to eq([dotacja])
    expect(search('oboz')).to eq([dotacja])
  end

  it 'finds by the document number' do
    expect(search('FV/12')).to eq([szkolenie])
    expect(search('um/5')).to eq([dotacja])
  end

  it 'finds by the name of the contractor' do
    expect(search('urzad')).to eq([dotacja])
    expect(search('acme')).to contain_exactly(szkolenie, other)
  end

  it 'finds by the contract number as it is printed, number/year' do
    expect(search('12/2026')).to eq([szkolenie])
    expect(search('120/2025')).to eq([dotacja])
    expect(search('12/2025')).to be_empty
  end

  it 'finds by the number alone' do
    expect(search('120')).to eq([dotacja])
  end

  it 'needs every word to match, in any field' do
    expect(search('acme szkolenie')).to eq([szkolenie])
    expect(search('acme dotacja')).to be_empty
  end

  it 'returns nothing for a blank query' do
    expect(search('')).to be_empty
    expect(search('   ')).to be_empty
    expect(search(nil)).to be_empty
  end

  it 'searches only the contracts it is given (what the person may read)' do
    scope = Settlement::ContractRecord.where(id: dotacja.id)

    expect(search('acme', scope)).to be_empty
    expect(search('dotacja', scope)).to eq([dotacja])
  end

  it 'lists the newest contract number first' do
    expect(search('acme')).to eq([szkolenie, other])
  end

  it 'returns at most 10 contracts' do
    create_list(:settlement_contract, 12, title: 'Wspólny tytuł')

    expect(search('wspolny').size).to eq(10)
  end

  it 'treats % and _ as plain characters, and is not fooled by SQL' do
    expect(search('%')).to be_empty
    expect(search('szkol_nie')).to be_empty
    expect(search("'; DROP TABLE contracts; --")).to be_empty
    expect(Settlement::ContractRecord.count).to eq(3)
  end

  it 'copes with a contract without a period date or a contractor' do
    create(:settlement_contract, title: 'Bez okresu', contractor: nil, period_date: nil, internal_number: 99)
      .tap { |contract| contract.update_columns(contractor_id: nil, period_date: nil) }

    expect(search('okresu').map(&:title)).to eq(['Bez okresu'])
    expect(search('99/2026').map(&:title)).not_to include('Bez okresu')
  end
end
