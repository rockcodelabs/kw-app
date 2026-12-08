# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Search do
  subject(:search) { described_class.new }

  let(:acme) { create(:settlement_contractor, name: 'ACME Sp. z o.o.', contact_name: 'Piotr Wiśniewski') }
  let(:leszno) { create(:settlement_contractor, name: 'Urząd Miasta Leszno') }
  let(:member) { create(:user, first_name: 'Jan', last_name: 'Kowalski') }

  let!(:agreement) do
    create(:archive_document, :agreement, contractor: acme, title: 'Umowa o dzieło', author: 'Anna Nowak',
                                          counterparty_name: 'Wojciech Żółciński', internal_number: 'KW/12/2026',
                                          external_number: 'UM/7/2026', document_date: Date.new(2026, 3, 12))
  end
  let!(:letter) do
    create(:archive_document, :letter, contractor: leszno, title: 'Pismo w sprawie dotacji',
                                       document_date: Date.new(2025, 5, 1))
  end
  let!(:with_member) do
    create(:archive_document, :agreement, member: member, title: 'Umowa wolontariatu',
                                          document_date: Date.new(2026, 6, 1))
  end
  let!(:undated) { create(:archive_document, title: 'Bez daty') }
  let!(:trashed) { create(:archive_document, :trashed, title: 'Umowa w koszu', document_date: Date.new(2026, 1, 1)) }

  def titles(relation)
    relation.map(&:title)
  end

  describe 'default' do
    it 'lists the active documents, newest document date first and undated ones last' do
      expect(search.call({}).to_a).to eq([with_member, agreement, letter, undated])
    end

    it 'does not list trashed documents' do
      expect(search.call({})).not_to include(trashed)
    end

    it 'searches the given scope, for example the trash' do
      expect(described_class.new(Archive::DocumentRecord.trashed).call({}).to_a).to eq([trashed])
    end

    it 'sorts documents with the same date by when they were added, newest first' do
      first = create(:archive_document, document_date: Date.new(2030, 1, 1))
      second = create(:archive_document, document_date: Date.new(2030, 1, 1))

      expect(search.call({}).first(2)).to eq([second, first])
    end
  end

  describe 'q (the search box)' do
    def found(query)
      search.call(q: query).to_a
    end

    it 'matches the title, ignoring case and Polish diacritics' do
      expect(found('dzielo')).to eq([agreement])
      expect(found('DZIEŁO')).to eq([agreement])
      expect(found('dotacj')).to eq([letter])
    end

    it 'matches the author' do
      expect(found('nowak')).to eq([agreement])
    end

    it 'matches the counterparty name written on the document' do
      expect(found('zolcinski')).to eq([agreement])
    end

    it 'matches the internal and the external number' do
      expect(found('KW/12')).to eq([agreement])
      expect(found('um/7/2026')).to eq([agreement])
    end

    it 'matches the linked contractor: name and contact person' do
      expect(found('acme')).to eq([agreement])
      expect(found('wisniewski')).to eq([agreement])
      expect(found('leszn')).to eq([letter])
    end

    it 'matches the linked member by first or last name' do
      expect(found('kowalski')).to eq([with_member])
      expect(found('jan')).to eq([with_member])
    end

    it 'needs every word to match, in any field' do
      expect(found('dotacji leszno')).to eq([letter])
      expect(found('jan wolontariatu')).to eq([with_member])
      expect(found('dotacji acme')).to be_empty
    end

    it 'finds nothing when nothing matches' do
      expect(found('zzzz')).to be_empty
    end

    it 'ignores blank and whitespace-only queries' do
      expect(found('')).to eq([with_member, agreement, letter, undated])
      expect(found('   ')).to eq([with_member, agreement, letter, undated])
      expect(search.call(q: nil).count).to eq(4)
    end

    it 'treats % and _ as plain characters, not as wildcards' do
      expect(found('%')).to be_empty
      expect(found('u_owa')).to be_empty
      create(:archive_document, title: '100% pewne')
      expect(titles(search.call(q: '100%'))).to eq(['100% pewne'])
    end

    it 'is not fooled by SQL in the query' do
      expect(found("'; DROP TABLE archive_documents; --")).to be_empty
      expect(Archive::DocumentRecord.count).to eq(5)
    end

    it 'does not duplicate a document that matches in several fields' do
      create(:archive_document, title: 'Leszno Leszno', counterparty_name: 'Leszno', author: 'Leszno')

      expect(found('leszno').count { |document| document.title == 'Leszno Leszno' }).to eq(1)
    end

    it 'looks at no more than the first words of a very long query' do
      expect { found((['umowa'] * 500).join(' ')) }.not_to raise_error
    end
  end

  describe 'filters' do
    it 'kind' do
      expect(search.call(kind: 'letter').to_a).to eq([letter])
      expect(search.call(kind: 'agreement').to_a).to eq([with_member, agreement])
    end

    it 'ignores an unknown kind' do
      expect(search.call(kind: 'invoice').count).to eq(4)
    end

    it 'year of the document date' do
      expect(search.call(year: '2026').to_a).to eq([with_member, agreement])
      expect(search.call(year: 2025).to_a).to eq([letter])
    end

    it 'ignores a year that is not a year' do
      expect(search.call(year: 'abc').count).to eq(4)
      expect(search.call(year: '99999').count).to eq(4)
    end

    it 'contractor' do
      expect(search.call(contractor_id: acme.id.to_s).to_a).to eq([agreement])
    end

    it 'member' do
      expect(search.call(user_id: member.id).to_a).to eq([with_member])
    end

    it 'documents without a contractor or member' do
      expect(search.call(unlinked: '1').to_a).to eq([undated])
      expect(search.call(unlinked: 'true').to_a).to eq([undated])
      expect(search.call(unlinked: 'on').to_a).to eq([undated])
    end

    it 'does not filter when unlinked is off' do
      expect(search.call(unlinked: '0').count).to eq(4)
      expect(search.call(unlinked: '').count).to eq(4)
    end

    it 'combines with each other and with the search box' do
      expect(search.call(kind: 'agreement', year: '2026', q: 'wolontariatu').to_a).to eq([with_member])
      expect(search.call(kind: 'letter', year: '2026')).to be_empty
    end
  end

  describe 'input' do
    it 'accepts string keys and permitted ActionController::Parameters' do
      params = ActionController::Parameters.new(q: 'dzielo', kind: 'agreement', evil: 'x').permit(:q, :kind)

      expect(search.call(params).to_a).to eq([agreement])
      expect(search.call('q' => 'dzielo').to_a).to eq([agreement])
    end

    it 'ignores unknown keys' do
      expect(search.call(deleted_at: 'x', foo: 1).count).to eq(4)
    end

    it 'works with unpermitted parameters too, using only the known keys' do
      params = ActionController::Parameters.new(q: 'dzielo', evil: { nested: 'x' })

      expect(search.call(params).to_a).to eq([agreement])
    end
  end

  describe 'the list needs no extra queries per row' do
    it 'preloads the contractor, the member and the pages' do
      create(:archive_page, document: agreement)
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }

      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
        search.call({}).each { |document| [document.contractor&.name, document.member&.last_name, document.pages.to_a] }
      end

      expect(queries.size).to be <= 4
    end
  end

  describe '.available_years' do
    it 'lists the years of the document dates in the scope, newest first' do
      expect(described_class.available_years(Archive::DocumentRecord.active)).to eq([2026, 2025])
    end

    it 'follows the scope' do
      expect(described_class.available_years(Archive::DocumentRecord.trashed)).to eq([2026])
    end

    it 'is empty without dates' do
      expect(described_class.available_years(Archive::DocumentRecord.where(id: undated.id))).to eq([])
    end
  end
end
