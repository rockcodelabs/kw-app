# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::SuggestFromText do
  subject(:operation) { described_class.new }

  let(:document) { create(:archive_document) }
  let(:letter) do
    <<~TEXT
      Urząd Miasta Leszna
      BPiNW.1431.72.2026.PJ Leszno, dnia 29 kwietnia 2026 roku
      Szanowny Panie,
      uprzejmie informuję, że wniosek został rozpatrzony. Z poważaniem
    TEXT
  end

  def add_page(text:, status: :done, position: nil, doc: document)
    page = create(:archive_page, doc_attributes(doc, position))
    page.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch(status.to_s), ocr_text: text)
    page.reload
  end

  def doc_attributes(doc, position)
    { document: doc }.merge(position ? { position: position } : {})
  end

  def suggest
    operation.call(document: document.reload)
  end

  describe 'a page that was read' do
    before { add_page(text: letter) }

    it 'suggests the fields found in the text' do
      result = suggest

      expect(result).to be_success
      expect(result.value![:fields]).to eq(
        kind: 'letter', title: 'Pismo - Urząd Miasta Leszna', document_date: Date.new(2026, 4, 29),
        external_number: 'BPiNW.1431.72.2026.PJ', counterparty_name: 'Urząd Miasta Leszna'
      )
    end

    it 'suggests the contractors that fit the sender, best first' do
      leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      create(:settlement_contractor, name: 'Fundacja Zupełnie Inna')

      expect(suggest.value![:contractors]).to eq([leszno])
    end

    it 'suggests members for the name of a person' do
      document.pages.first.update_columns(ocr_text: "UMOWA O DZIEŁO\nzawarta pomiędzy Klubem Wysokogórskim Kraków, zwanym dalej Zamawiającym,\na Panem Wojciechem Żółcińskim, zwanym dalej Wykonawcą")
      member = create(:user, first_name: 'Wojciech', last_name: 'Żółciński')

      expect(suggest.value![:members]).to eq([member])
    end

    it 'has empty lists when nobody fits' do
      expect(suggest.value!).to include(contractors: [], members: [])
    end

    it 'never changes the document or its pages' do
      create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      before = [document.reload.attributes, document.pages.map(&:attributes), document.versions.count]

      suggest

      expect([document.reload.attributes, document.pages.reload.map(&:attributes), document.versions.count]).to eq(before)
    end
  end

  describe 'contractors by NIP' do
    let!(:acme) { create(:settlement_contractor, name: 'ACME Sp. z o.o.', nip: '525-224-84-81') }

    it 'finds a contractor by a NIP in the text, even when the name does not match' do
      add_page(text: "UMOWA O DZIEŁO\nzawarta pomiędzy Klubem Wysokogórskim Kraków a Panem Janem Kowalskim\nNIP 5252248481")

      expect(suggest.value![:contractors]).to eq([acme])
    end

    it 'puts the contractor found by NIP before those found by name' do
      leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      add_page(text: "#{letter}\nNIP 525-224-84-81")

      expect(suggest.value![:contractors]).to eq([acme, leszno])
    end

    it 'lists a contractor found both ways once' do
      leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno', nip: '7742901216')
      add_page(text: "#{letter}\nNIP 774-290-12-16")

      expect(suggest.value![:contractors]).to eq([leszno])
    end

    it 'does not take digits with a wrong check digit for a NIP' do
      add_page(text: 'NIP 5252248482')

      expect(suggest.value![:contractors]).to be_empty
    end
  end

  describe 'which pages are read' do
    it 'reads the first two pages together, so the signature page can add a NIP' do
      acme = create(:settlement_contractor, name: 'ACME', nip: '5252248481')
      add_page(text: letter, position: 1)
      add_page(text: 'Podpisano. NIP 525-224-84-81', position: 2)

      result = suggest.value!

      expect(result[:fields][:document_date]).to eq(Date.new(2026, 4, 29))
      expect(result[:contractors]).to include(acme)
    end

    it 'does not read the third page' do
      create(:settlement_contractor, name: 'ACME', nip: '5252248481')
      add_page(text: letter, position: 1)
      add_page(text: 'nic', position: 2)
      add_page(text: 'NIP 525-224-84-81', position: 3)

      expect(suggest.value![:contractors].map(&:name)).not_to include('ACME')
    end

    it 'reads the pages in the order of their positions, not of their creation' do
      add_page(text: 'Kraków, 01.01.2026 r. druga strona', position: 2)
      add_page(text: letter, position: 1)

      expect(suggest.value![:fields][:document_date]).to eq(Date.new(2026, 4, 29))
    end

    it 'goes on with the second page when the first could not be read' do
      add_page(text: nil, status: :failed, position: 1)
      add_page(text: letter, position: 2)

      expect(suggest.value![:fields][:kind]).to eq('letter')
    end

    it 'skips a PDF in front of the first photo' do
      add_page(text: nil, status: :skipped, position: 1)
      add_page(text: letter, position: 2)

      expect(suggest.value![:fields][:kind]).to eq('letter')
    end

    it 'uses the first page alone while the second is still being read' do
      add_page(text: letter, position: 1)
      add_page(text: nil, status: :pending, position: 2)

      expect(suggest).to be_success
    end

    it 'never uses the text of another document' do
      other = create(:archive_document)
      add_page(text: letter, doc: other)
      add_page(text: 'Zupełnie inny tekst bez danych')

      expect(suggest.value![:fields]).to eq({})
    end
  end

  describe 'when there is nothing to read yet' do
    it 'says the text is still being read while the first page is pending' do
      add_page(text: nil, status: :pending)

      expect(suggest).to eq(Dry::Monads::Failure(:pending))
    end

    it 'says there is no text for a document without pages' do
      expect(suggest).to eq(Dry::Monads::Failure(:no_text))
    end

    it 'says there is no text when every page failed or is a PDF' do
      add_page(text: nil, status: :failed, position: 1)
      add_page(text: nil, status: :skipped, position: 2)

      expect(suggest).to eq(Dry::Monads::Failure(:no_text))
    end

    it 'says there is no text when the pages were read but are blank' do
      add_page(text: '', position: 1)
      add_page(text: "  \n", position: 2)

      expect(suggest).to eq(Dry::Monads::Failure(:no_text))
    end
  end

  it 'answers with empty suggestions, not an error, when the text names nothing it can use' do
    add_page(text: "Jakiś tekst\nbez żadnych danych")

    expect(suggest.value!).to eq(fields: {}, contractors: [], members: [])
  end

  it 'works for a document in the trash (a read-only preview)' do
    document.update!(deleted_at: Time.current)
    add_page(text: letter)

    expect(suggest).to be_success
  end
end
