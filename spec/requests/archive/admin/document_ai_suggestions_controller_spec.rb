# frozen_string_literal: true

require 'rails_helper'

# The "Podpowiedz z AI (OpenAI)" button: the first photo pages go to OpenAI (mocked here, no live calls), the answer
# is shown in the edit form like the local suggestion, and nothing is saved until "Zapisz".
RSpec.describe 'Archive::Admin::DocumentAiSuggestions', type: :request do
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
    stub_const('ENV', ENV.to_h.merge('OPENAI_API_KEY' => 'test-key'))
  end

  let(:endpoint) { 'https://api.openai.com/v1/responses' }
  let(:office) { create(:user, :with_membership, roles: ['office']) }
  let(:document) { create(:archive_document, title: nil) }
  let!(:page) { create(:archive_page, document: document) }
  let(:answer) do
    {
      'kind' => 'letter', 'title' => 'Pismo - Zwołanie Wyborczego Walnego Zebrania', 'author' => 'Jan Nowak',
      'document_date' => '2025-03-04', 'external_number' => '03/03/2025', 'counterparty_name' => 'Urząd Miasta Leszna'
    }
  end

  def completed_response(fields)
    { status: 'completed',
      output: [{ type: 'message', role: 'assistant', content: [{ type: 'output_text', text: fields.to_json }] }] }.to_json
  end

  def stub_openai(fields = answer)
    stub_request(:post, endpoint).to_return(body: completed_response(fields))
  end

  def page_html
    Nokogiri::HTML(response.body)
  end

  def input(id)
    page_html.at_css("##{id}")
  end

  def sign_in_with(roles)
    sign_in(create(:user, :with_membership, roles: roles))
  end

  def follow_message
    follow_redirect!
    response.body
  end

  it 'is routed in Polish' do
    expect(archive_document_ai_suggestion_path(document)).to eq("/archiwum/dokumenty/#{document.id}/podpowiedz-ai")
  end

  describe 'POST (suggest with AI)' do
    context 'when signed in as the office' do
      before { sign_in(office) }

      it 'sends the photo to OpenAI and shows the edit form prefilled with the answer' do
        request = stub_openai

        post archive_document_ai_suggestion_path(document)

        expect(request).to have_been_requested.once
        expect(response).to have_http_status(:ok)
        expect(input('document_kind').at_css('option[selected]')['value']).to eq('letter')
        expect(input('document_title')['value']).to eq('Pismo - Zwołanie Wyborczego Walnego Zebrania')
        expect(input('document_author')['value']).to eq('Jan Nowak')
        expect(input('document_document_date')['value']).to eq('2025-03-04')
        expect(input('document_external_number')['value']).to eq('03/03/2025')
        expect(input('document_counterparty_name')['value']).to eq('Urząd Miasta Leszna')
      end

      it 'sends only the stored photo of the page, never anything else about the document' do
        stub_request(:post, endpoint).to_return do |http|
          content = JSON.parse(http.body).fetch('input').first.fetch('content')
          expect(content.map { |part| part['type'] }).to eq(%w[input_text input_image])
          expect(content.last['image_url']).to start_with('data:image/jpeg;base64,')
          expect(http.body).not_to include(office.email)
          { body: completed_response(answer) }
        end

        post archive_document_ai_suggestion_path(document)

        expect(response).to have_http_status(:ok)
      end

      it 'says that the pages were sent to an external service and that nothing is saved yet' do
        stub_openai

        post archive_document_ai_suggestion_path(document)

        expect(response.body).to include('OpenAI', 'Nic nie zostało jeszcze zapisane')
        expect(page_html.at_css('#suggested_title').text).to include('Podpowiedź AI')
      end

      it 'sends the form to the normal update and saves nothing and writes no history' do
        stub_openai
        before = [document.reload.attributes, document.versions.count]

        post archive_document_ai_suggestion_path(document)

        form = page_html.at_css('form.archive-form')
        expect(form['action']).to eq(archive_document_path(document))
        expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
        expect([document.reload.attributes, document.versions.count]).to eq(before)
      end

      it 'highlights what would change and shows what was there before' do
        document.update!(title: 'Moje pismo')
        stub_openai

        post archive_document_ai_suggestion_path(document)

        expect(page_html.at_css('#suggested_title').text).to include('Było: Moje pismo')
        expect(page_html.css('.archive-field--suggested').size).to eq(6)
      end

      it 'offers the contractors that fit the name of the other side' do
        leszno = create(:settlement_contractor, name: 'Urząd Miasta Leszno')
        stub_openai

        post archive_document_ai_suggestion_path(document)

        form = page_html.css('form').find { |f| f['action'] == archive_document_counterparty_path(document) }
        expect(form.at_css('input[name="contractor_id"]')['value']).to eq(leszno.id.to_s)
      end

      it 'escapes what the service wrote' do
        stub_openai(answer.merge('title' => '<script>alert(1)</script>'))

        post archive_document_ai_suggestion_path(document)

        expect(response.body).not_to include('<script>alert(1)</script>')
      end

      it 'is private and never cached' do
        stub_openai

        post archive_document_ai_suggestion_path(document)

        expect(response.headers['Cache-Control']).to include('no-store')
      end

      {
        'timeout' => [->(request) { request.to_timeout }, 'nie odpowiedziała na czas'],
        'an HTTP error' => [->(request) { request.to_return(status: 500, body: 'secret upstream') }, 'nie zadziałała'],
        'a network error' => [->(request) { request.to_raise(Errno::ECONNREFUSED) }, 'nie zadziałała'],
        'a refusal' => [lambda { |request|
          request.to_return(body: { status: 'completed', output: [{ type: 'message', role: 'assistant', content: [{ type: 'refusal', refusal: 'x' }] }] }.to_json)
        }, 'nie odczytała']
      }.each do |name, (stubber, message)|
        it "goes back to the document with a message after #{name}, and keeps manual entry" do
          stubber.call(stub_request(:post, endpoint))

          post archive_document_ai_suggestion_path(document)

          expect(response).to have_http_status(:see_other)
          expect(response).to redirect_to(archive_document_path(document))
          body = follow_message
          expect(body).to include(message)
          expect(body).not_to include('secret upstream')
          expect(document.reload.title).to be_nil
        end
      end

      it 'says so when the service found nothing' do
        stub_openai(answer.transform_values { nil })

        post archive_document_ai_suggestion_path(document)

        expect(follow_message).to include('Nic nie rozpoznano')
      end

      it 'does not call the service for a document without a photo' do
        page.update_columns(content_type: 'application/pdf')

        post archive_document_ai_suggestion_path(document)

        expect(a_request(:post, endpoint)).not_to have_been_made
        expect(follow_message).to include('potrzebuje zdjęcia')
      end

      it 'redirects for a document that does not exist, without calling the service' do
        post archive_document_ai_suggestion_path(document_id: 0)

        expect(response).to have_http_status(:found)
        expect(a_request(:post, endpoint)).not_to have_been_made
      end
    end

    it 'says it is not switched on when there is no API key, without calling the service' do
      stub_const('ENV', ENV.to_h.except('OPENAI_API_KEY'))
      sign_in(office)

      post archive_document_ai_suggestion_path(document)

      expect(follow_message).to include('nie jest tu włączona')
      expect(a_request(:post, endpoint)).not_to have_been_made
    end

    %w[office_king admin].each do |role|
      it "tells #{role} that a document in the trash cannot be changed, without calling the service" do
        document.update!(deleted_at: Time.current)
        sign_in_with([role])

        post archive_document_ai_suggestion_path(document)

        expect(follow_message).to include('Dokument jest w koszu')
        expect(a_request(:post, endpoint)).not_to have_been_made
      end
    end

    [[], %w[marketing], %w[library], %w[business_courses], %w[financial_management],
     %w[secondary_management]].each do |roles|
      it "refuses #{roles.empty? ? 'a plain member' : roles.first} without calling the service" do
        sign_in_with(roles)

        post archive_document_ai_suggestion_path(document)

        expect(response).to have_http_status(:found)
        expect(a_request(:post, endpoint)).not_to have_been_made
      end
    end

    it 'sends a visitor who is not signed in to the sign-in page, without calling the service' do
      post archive_document_ai_suggestion_path(document)

      expect(response.location).to include('/users/sign_in')
      expect(a_request(:post, endpoint)).not_to have_been_made
    end
  end

  describe 'the document screen' do
    before { sign_in(office) }

    def ai_form
      page_html.css('#document-suggestion form').find { |f| f['action'] == archive_document_ai_suggestion_path(document) }
    end

    it 'offers the AI button with a warning that the pages leave the server, and asks before sending' do
      get archive_document_path(document)

      expect(ai_form).to be_present
      expect(ai_form['data-confirm']).to include('OpenAI')
      expect(ai_form.at_css('button').text).to include('Podpowiedz z AI')
      expect(page_html.at_css('#document-suggestion').text).to include('wysłane do zewnętrznej usługi')
    end

    it 'does not offer it where no API key is set (production until it is switched on)' do
      stub_const('ENV', ENV.to_h.except('OPENAI_API_KEY'))

      get archive_document_path(document)

      expect(ai_form).to be_nil
      expect(page_html.at_css('#document-suggestion').text).not_to include('OpenAI')
    end

    it 'shows it disabled, with the reason, for a document without a photo' do
      page.update_columns(content_type: 'application/pdf')

      get archive_document_path(document)

      expect(ai_form).to be_nil
      expect(page_html.at_css('#document-suggestion button[disabled]').text).to include('Podpowiedz z AI')
      expect(page_html.at_css('#document-suggestion').text).to include('zdjęcia')
    end

    it 'is available while the local reading is still pending' do
      page.update_columns(ocr_status: Archive::PageRecord.ocr_statuses.fetch('pending'))

      get archive_document_path(document)

      expect(ai_form).to be_present
    end

    it 'is not offered for a document in the trash' do
      document.update!(deleted_at: Time.current)
      sign_in_with(['office_king'])

      get archive_document_path(document)

      expect(page_html.at_css('#document-suggestion')).to be_nil
    end
  end
end
