# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Inventory::VisionClient do
  subject(:result) do
    described_class.new(api_key: api_key, model: 'test-model')
                   .call(images: images, tags: tags, regions: regions, item_text: item_text)
  end

  let(:regions) { [] }
  let(:item_text) { nil }

  let(:api_key) { 'test-key' }
  let(:endpoint) { 'https://api.openai.com/v1/responses' }
  let(:images) do
    [
      { kind: :cover, content_type: 'image/png', data: "\x00\xFF".b },
      { kind: :contents, content_type: 'image/jpeg', data: 'abc'.b }
    ]
  end
  let(:tags) { [{ id: 42, name: 'Tatry' }] }
  let(:metadata) do
    {
      'title' => 'Tatry', 'original_title' => nil, 'publisher' => nil, 'edition_info' => nil,
      'doc_type' => 'guide', 'region' => nil, 'description' => nil, 'notes' => nil, 'year' => 2022,
      'authors' => [], 'disciplines' => ['wspinaczkowy'], 'countries' => ['Polska'], 'tag_ids' => [42]
    }
  end

  def completed_response(*content)
    {
      status: 'completed',
      output: [{ type: 'reasoning' }, { type: 'message', role: 'assistant', content: content }]
    }.to_json
  end

  it 'posts a private structured Responses request and returns the parsed metadata' do
    request = stub_request(:post, endpoint)
              .with(headers: { 'Authorization' => 'Bearer test-key', 'Content-Type' => 'application/json' })
    request.to_return do |http|
      payload = JSON.parse(http.body)
      expect(payload).to include('model' => 'test-model', 'store' => false)
      content = payload.fetch('input').first.fetch('content')
      expect(content.first.fetch('text')).to include('"tags":[{"id":42,"name":"Tatry"}]')
      expect(content.drop(1)).to eq([
        { 'type' => 'input_text', 'text' => 'Scan kind: cover' },
        { 'type' => 'input_image', 'image_url' => 'data:image/png;base64,AP8=' },
        { 'type' => 'input_text', 'text' => 'Scan kind: contents' },
        { 'type' => 'input_image', 'image_url' => 'data:image/jpeg;base64,YWJj' }
      ])
      format = payload.dig('text', 'format')
      expect(format).to include('type' => 'json_schema', 'strict' => true)
      schema = format.fetch('schema')
      expect(schema).to include('type' => 'object', 'additionalProperties' => false)
      expect(schema.fetch('required')).to match_array(metadata.keys)
      expect(schema.fetch('properties')).to eq(
        %w[title original_title publisher edition_info doc_type description notes]
          .index_with { { 'type' => %w[string null] } }
          .merge('region' => { 'type' => %w[string null], 'enum' => [nil] },
                 'year' => { 'type' => %w[integer null] },
                 'authors' => { 'type' => 'array', 'items' => { 'type' => 'string' } },
                 'disciplines' => { 'type' => 'array', 'items' => { 'type' => 'string' } },
                 'countries' => { 'type' => 'array', 'items' => { 'type' => 'string' } },
                 'tag_ids' => { 'type' => 'array', 'items' => { 'type' => 'integer' } })
      )
      { body: completed_response({ type: 'output_text', text: metadata.to_json }) }
    end

    expect(result.value!).to eq(metadata)
    expect(request).to have_been_requested.once
  end

  context 'with the shelves (regions) of the library' do
    let(:regions) do
      [{ name: 'Bałkany', countries: ['Serbia', 'Bośnia i Hercegowina'] }, { name: 'Różne', countries: [] }]
    end

    it 'lets the model choose the region only from the shelf names (or null) and shows their countries' do
      request = stub_request(:post, endpoint)
      request.to_return do |http|
        payload = JSON.parse(http.body)
        region = payload.dig('text', 'format', 'schema', 'properties', 'region')
        expect(region).to eq('type' => %w[string null], 'enum' => ['Bałkany', 'Różne', nil])
        catalog = payload.fetch('input').first.fetch('content').first.fetch('text')
        expect(catalog).to include('"regions":[{"name":"Bałkany","countries":["Serbia","Bośnia i Hercegowina"]},{"name":"Różne","countries":[]}]')
        expect(payload.fetch('instructions')).to match(/region.*only from the supplied\s+regions/m)
        { body: completed_response({ type: 'output_text', text: metadata.merge('region' => 'Bałkany').to_json }) }
      end

      expect(result.value!['region']).to eq('Bałkany')
      expect(request).to have_been_requested.once
    end
  end

  context 'from the title only (no scans)' do
    let(:images) { [] }
    let(:item_text) { { title: 'Przewodnik po Serbii', original_title: nil, publisher: 'Explo', doc_type: 'guide' } }

    it 'sends the known item data as text, no image, and tells the model to stay with it' do
      request = stub_request(:post, endpoint)
      request.to_return do |http|
        payload = JSON.parse(http.body)
        content = payload.fetch('input').first.fetch('content')
        expect(content.size).to eq(2)
        expect(content.map { |part| part['type'] }).to eq(%w[input_text input_text])
        expect(content.last.fetch('text')).to include('Known item data', '"title":"Przewodnik po Serbii"', '"publisher":"Explo"')
        expect(payload.to_s).not_to include('input_image')
        expect(payload.fetch('instructions')).to include('When no scans are supplied')
        { body: completed_response({ type: 'output_text', text: metadata.to_json }) }
      end

      expect(result).to be_success
      expect(request).to have_been_requested.once
    end
  end

  it 'sends no item data when none is given (photo path unchanged)' do
    request = stub_request(:post, endpoint)
    request.to_return do |http|
      content = JSON.parse(http.body).fetch('input').first.fetch('content')
      expect(content.map { |part| part['text'].to_s }.join).not_to include('Known item data')
      { body: completed_response({ type: 'output_text', text: metadata.to_json }) }
    end

    expect(result).to be_success
  end

  context 'without an API key' do
    let(:api_key) { ' ' }

    it 'returns a failure without making a request' do
      expect(result.failure).to eq(:missing_api_key)
      expect(a_request(:post, endpoint)).not_to have_been_made
    end
  end

  it 'redacts upstream HTTP errors' do
    stub_request(:post, endpoint).to_return(status: 429, body: 'private upstream error')
    expect(result.failure).to eq(:api_error)
  end

  it 'reports a timeout without retrying' do
    request = stub_request(:post, endpoint).to_timeout
    expect(result.failure).to eq(:timeout)
    expect(request).to have_been_requested.once
  end

  it 'redacts network errors' do
    stub_request(:post, endpoint).to_raise(Errno::ECONNREFUSED.new('private connection details'))
    expect(result.failure).to eq(:network_error)
  end

  it 'reports refusal without exposing the refusal text' do
    stub_request(:post, endpoint).to_return(body: completed_response({ type: 'refusal', refusal: 'private text' }))
    expect(result.failure).to eq(:refusal)
  end

  it 'reports incomplete responses before parsing their output' do
    body = { status: 'incomplete', incomplete_details: { reason: 'max_output_tokens' } }.to_json
    stub_request(:post, endpoint).to_return(body: body)
    expect(result.failure).to eq(:incomplete)
  end

  it 'rejects malformed response JSON' do
    stub_request(:post, endpoint).to_return(body: 'private non-JSON response')
    expect(result.failure).to eq(:invalid_json)
  end

  it 'rejects malformed metadata JSON' do
    stub_request(:post, endpoint).to_return(body: completed_response({ type: 'output_text', text: 'private text' }))
    expect(result.failure).to eq(:invalid_json)
  end

  it 'rejects completed responses without an output text part' do
    stub_request(:post, endpoint).to_return(body: completed_response)
    expect(result.failure).to eq(:invalid_response)
  end

  it 'rejects metadata that is not a JSON object' do
    stub_request(:post, endpoint).to_return(body: completed_response({ type: 'output_text', text: '[]' }))
    expect(result.failure).to eq(:invalid_response)
  end
end
