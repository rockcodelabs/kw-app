# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::MatchCounterparty do
  subject(:operation) { described_class.new }

  let!(:leszno) { create(:settlement_contractor, name: 'Urząd Miasta Leszno') }
  let!(:krakow_city) { create(:settlement_contractor, name: 'Urząd Miasta Krakowa') }
  let!(:club) { create(:settlement_contractor, name: 'Klub Wysokogórski Kraków', nip: '675-123-45-67') }
  let!(:cyber) { create(:settlement_contractor, name: 'Fundacja Cyber-Complex') }
  let!(:acme) { create(:settlement_contractor, name: 'ACME Sp. z o.o.', nip: '5252248481') }
  let!(:wojciech) { create(:user, first_name: 'Wojciech', last_name: 'Żółciński') }
  let!(:anna_nowak) { create(:user, first_name: 'Anna', last_name: 'Nowak') }
  let!(:jan) { create(:user, first_name: 'Jan', last_name: 'Kowalski') }
  let!(:anna_kowalska) { create(:user, first_name: 'Anna', last_name: 'Kowalska') }

  def match(**args)
    operation.call(**args).value!
  end

  it 'always succeeds, with contractors and members' do
    result = operation.call(name: 'cokolwiek')

    expect(result).to be_success
    expect(result.value!.keys).to contain_exactly(:contractors, :members)
  end

  describe 'contractors' do
    it 'finds an institution by its name in another case form, ignoring the generic words' do
      expect(match(name: 'Urząd Miasta Leszna')[:contractors]).to eq([leszno])
    end

    it 'puts the exact city first and does not mix up two cities' do
      expect(match(name: 'URZĄD MIASTA KRAKOWA')[:contractors].first).to eq(krakow_city)
      expect(match(name: 'URZĄD MIASTA KRAKOWA')[:contractors]).not_to include(leszno)
    end

    it 'finds a name written without diacritics or in capitals' do
      expect(match(name: 'URZAD MIASTA LESZNO')[:contractors]).to eq([leszno])
    end

    it 'still suggests a contractor when OCR garbled one word' do
      expect(match(name: 'Fundacja Cyber-Compiex')[:contractors]).to eq([cyber])
    end

    it 'suggests nothing for an unknown institution' do
      expect(match(name: 'Urząd Marszałkowski Województwa Podlaskiego')[:contractors]).to be_empty
    end

    it 'suggests nothing when only generic words are given' do
      expect(match(name: 'Urząd Miasta')[:contractors]).to be_empty
    end

    it 'finds a contractor by NIP in any format, and ranks it first' do
      expect(match(nip: '675 123 45 67')[:contractors]).to eq([club])
      expect(match(nip: '675-123-45-67')[:contractors]).to eq([club])
      expect(match(nip: '5252248481')[:contractors]).to eq([acme])
      expect(match(name: 'Urząd Miasta Leszna', nip: '6751234567')[:contractors].first).to eq(club)
    end

    it 'ignores a NIP that is not 10 digits' do
      expect(match(nip: '12345')[:contractors]).to be_empty
    end

    it 'returns at most the given number of suggestions' do
      create_list(:settlement_contractor, 4) { |contractor, i| contractor.update!(name: "Leszno Firma #{i}") }

      expect(match(name: 'Leszno', limit: 3)[:contractors].size).to eq(3)
    end
  end

  describe 'members' do
    it 'finds a member by first and last name, in any order and case' do
      expect(match(name: 'WOJCIECH ŻÓŁCIŃSKI')[:members]).to eq([wojciech])
      expect(match(name: 'Żółciński Wojciech')[:members]).to eq([wojciech])
      expect(match(name: 'wojciech zolcinski')[:members]).to eq([wojciech])
    end

    it 'finds a member by the inflected last name' do
      expect(match(name: 'Wojciechem Żółcińskim')[:members]).to eq([wojciech])
    end

    it 'finds a member by the last name alone' do
      expect(match(name: 'Żółciński')[:members]).to eq([wojciech])
    end

    it 'puts the member whose first name also matches first' do
      expect(match(name: 'Jan Kowalski')[:members].first).to eq(jan)
      expect(match(name: 'Anna Kowalska')[:members].first).to eq(anna_kowalska)
    end

    it 'does not suggest members for an institution name' do
      expect(match(name: 'Urząd Miasta Leszna')[:members]).to be_empty
    end

    it 'suggests nothing for a first name only that nobody else shares' do
      expect(match(name: 'Wojciech')[:members]).to eq([wojciech])
    end
  end

  describe 'empty input' do
    it 'returns no suggestions' do
      expect(match(name: nil)).to eq(contractors: [], members: [])
      expect(match(name: '   ')).to eq(contractors: [], members: [])
      expect(match).to eq(contractors: [], members: [])
    end
  end

  it 'is not fooled by SQL or LIKE characters in the name' do
    expect(match(name: "'; DROP TABLE contractors; --")).to eq(contractors: [], members: [])
    expect(match(name: '%%%%')).to eq(contractors: [], members: [])
    expect(Settlement::ContractorRecord.count).to eq(5)
  end
end
