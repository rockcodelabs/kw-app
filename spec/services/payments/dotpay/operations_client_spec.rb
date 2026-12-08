# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Payments::Dotpay::OperationsClient do
  subject(:client) { described_class.new(base_url: base_url, login: 'seller', password: 'secret') }

  let(:base_url) { 'https://ssl.dotpay.pl/s2/login/api/v1/' }
  let(:url) { %r{\Ahttps://ssl\.dotpay\.pl/s2/login/api/v1/operations/} }

  describe '#page' do
    it 'asks for one page of operations of an account and type, with basic auth' do
      stub = stub_request(:get, url)
             .with(query: { account_id: '216756', type: 'payout', format: 'json', page: '2' }, basic_auth: %w[seller secret])
             .to_return(body: { count: 150, results: [{ 'number' => 'M1-1' }] }.to_json)

      result = client.page(account_id: '216756', type: 'payout', page: 2)

      expect(stub).to have_been_requested
      expect(result.value!).to eq(count: 150, results: [{ 'number' => 'M1-1' }])
    end

    it 'adds the status filter when given' do
      stub = stub_request(:get, url).with(query: hash_including('status' => 'completed'))
                                    .to_return(body: { count: 0, results: [] }.to_json)

      client.page(account_id: '1', type: 'payment', status: 'completed')

      expect(stub).to have_been_requested
    end

    it 'fails with a message that has no credentials for a non-200 answer' do
      stub_request(:get, url).with(query: hash_including({})).to_return(status: 401, body: 'nope')

      result = client.page(account_id: '1', type: 'payout')

      expect(result).to be_failure
      expect(result.failure).to eq([:request_failed, 'HTTP 401'])
    end

    it 'fails for a body that is not JSON' do
      stub_request(:get, url).with(query: hash_including({})).to_return(body: '<html>')

      expect(client.page(account_id: '1', type: 'payout').failure.first).to eq(:request_failed)
    end

    it 'fails on a network error' do
      stub_request(:get, url).with(query: hash_including({})).to_timeout

      expect(client.page(account_id: '1', type: 'payout').failure.first).to eq(:request_failed)
    end

    it 'refuses to send credentials to a host that is not Dotpay or Przelewy24' do
      other = described_class.new(base_url: 'https://evil.example/api/', login: 'seller', password: 'secret')

      expect(other.page(account_id: '1', type: 'payout').failure.first).to eq(:host_not_allowed)
    end

    it 'works with the new Przelewy24 host' do
      przelewy = described_class.new(base_url: 'https://dproxy.przelewy24.pl/s2/login/api/v1/', login: 'a', password: 'b')
      stub_request(:get, %r{\Ahttps://dproxy\.przelewy24\.pl/s2/login/api/v1/operations/})
        .with(query: hash_including({})).to_return(body: { count: 0, results: [] }.to_json)

      expect(przelewy.page(account_id: '1', type: 'payout')).to be_success
    end
  end
end
