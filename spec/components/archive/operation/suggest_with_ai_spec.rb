# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Operation::SuggestWithAi do
  subject(:operation) { described_class.new(client: client) }

  let(:client) { instance_double(Archive::VisionClient) }
  let(:document) { create(:archive_document) }
  let(:answer) do
    {
      'kind' => 'letter', 'title' => 'Pismo - Zwołanie zebrania', 'author' => 'Jan Nowak',
      'document_date' => '2025-03-04', 'external_number' => '03/03/2025', 'counterparty_name' => 'Urząd Miasta Leszna'
    }
  end

  def add_page(position: nil, pdf: false)
    page = create(:archive_page, { document: document }.merge(position ? { position: position } : {}))
    page.update_columns(content_type: 'application/pdf') if pdf
    page
  end

  def suggest
    operation.call(document: document.reload)
  end

  before do
    allow(client).to receive(:call).and_return(Dry::Monads::Success(answer))
  end

  describe 'which pages are sent' do
    it 'sends the stored photo of the first page, with its content type' do
      page = add_page

      suggest

      expect(client).to have_received(:call).with(
        images: [{ content_type: 'image/jpeg', data: File.binread(page.reload.file.path) }]
      )
    end

    it 'sends at most the first two photo pages, in order' do
      pages = Array.new(4) { |index| add_page(position: index + 1) }

      suggest

      expect(client).to have_received(:call) do |images:|
        expect(images.size).to eq(2)
        expect(images.map { |image| image[:data] })
          .to eq(pages.first(2).map { |page| File.binread(page.reload.file.path) })
      end
    end

    it 'skips a PDF page (it is not a photo) and takes the next photos' do
      add_page(position: 1, pdf: true)
      photo = add_page(position: 2)

      suggest

      expect(client).to have_received(:call).with(
        images: [{ content_type: 'image/jpeg', data: File.binread(photo.reload.file.path) }]
      )
    end

    it 'fails with :no_images, without calling the service, for a document without photos' do
      expect(suggest).to eq(Dry::Monads::Failure(:no_images))

      add_page(pdf: true)
      expect(suggest).to eq(Dry::Monads::Failure(:no_images))
      expect(client).not_to have_received(:call)
    end

    it 'fails without calling the service when the stored photo cannot be read' do
      page = add_page
      FileUtils.rm(page.reload.file.path)

      expect(suggest).to eq(Dry::Monads::Failure(:not_found))
      expect(client).not_to have_received(:call)
    end

    it 'fails without calling the service when the storage cannot be reached' do
      add_page
      allow_any_instance_of(Archive::FileStore).to receive(:read).and_return(Dry::Monads::Failure(:storage_error))

      expect(suggest).to eq(Dry::Monads::Failure(:storage_error))
      expect(client).not_to have_received(:call)
    end
  end

  describe 'the suggestion' do
    before { add_page }

    it 'has the same shape as the local one: fields (the date as a Date), contractors and members' do
      result = suggest

      expect(result).to be_success
      expect(result.value!).to eq(
        fields: {
          kind: 'letter', title: 'Pismo - Zwołanie zebrania', author: 'Jan Nowak',
          document_date: Date.new(2025, 3, 4), external_number: '03/03/2025', counterparty_name: 'Urząd Miasta Leszna'
        },
        contractors: [], members: []
      )
    end

    it 'fills the author, which the local suggestion never guesses' do
      expect(suggest.value![:fields]).to include(author: 'Jan Nowak')
    end

    it 'suggests the contractors and members that fit the name of the other side' do
      leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      create(:settlement_contractor, name: 'Fundacja Zupełnie Inna')

      expect(suggest.value![:contractors]).to eq([leszno])
    end

    it 'leaves out what the service did not find (null) and blank text' do
      allow(client).to receive(:call).and_return(
        Dry::Monads::Success(answer.merge('author' => nil, 'counterparty_name' => '  ', 'external_number' => ''))
      )

      expect(suggest.value![:fields].keys).to match_array(%i[kind title document_date])
    end

    it 'cleans the text: stripped, on one line' do
      allow(client).to receive(:call)
        .and_return(Dry::Monads::Success(answer.merge('title' => "  Pismo\n  w sprawie   zebrania ")))

      expect(suggest.value![:fields][:title]).to eq('Pismo w sprawie zebrania')
    end

    it 'drops a value that is not valid but keeps the rest' do
      bad = answer.merge('kind' => 'contract', 'document_date' => '2025-13-45', 'title' => 'a' * 300)
      allow(client).to receive(:call).and_return(Dry::Monads::Success(bad))

      expect(suggest.value![:fields]).to eq(
        author: 'Jan Nowak', external_number: '03/03/2025', counterparty_name: 'Urząd Miasta Leszna'
      )
    end

    it 'drops a date that is out of range' do
      allow(client).to receive(:call).and_return(Dry::Monads::Success(answer.merge('document_date' => '1650-01-01')))

      expect(suggest.value![:fields]).not_to have_key(:document_date)
    end

    it 'takes only the known fields: anything else the service sends is ignored' do
      allow(client).to receive(:call)
        .and_return(Dry::Monads::Success(answer.merge('deleted_at' => '2020-01-01', 'contractor_id' => 1, 'user_id' => 2)))

      expect(suggest.value![:fields].keys).to match_array(%i[kind title author document_date external_number counterparty_name])
    end

    it 'does not take markup as anything special (it is shown escaped), only plain text' do
      allow(client).to receive(:call)
        .and_return(Dry::Monads::Success(answer.merge('title' => '<script>alert(1)</script>')))

      expect(suggest.value![:fields][:title]).to eq('<script>alert(1)</script>')
    end

    it 'fails with :nothing_found when the service found nothing at all' do
      allow(client).to receive(:call)
        .and_return(Dry::Monads::Success(answer.transform_values { nil }))

      expect(suggest).to eq(Dry::Monads::Failure(:nothing_found))
    end

    it 'never changes the document, its pages or its history' do
      create(:settlement_contractor, name: 'Urząd Miasta Leszno')
      before = [document.reload.attributes, document.pages.map(&:attributes), document.versions.count]

      suggest

      expect([document.reload.attributes, document.pages.reload.map(&:attributes), document.versions.count]).to eq(before)
    end
  end

  describe 'when the service fails' do
    before { add_page }

    %i[missing_api_key timeout network_error api_error incomplete refusal invalid_json invalid_response].each do |reason|
      it "passes on #{reason}" do
        allow(client).to receive(:call).and_return(Dry::Monads::Failure(reason))

        expect(suggest).to eq(Dry::Monads::Failure(reason))
      end
    end
  end

  it 'uses the real client by default' do
    expect(described_class.new.instance_variable_get(:@client)).to be_a(Archive::VisionClient)
  end
end
