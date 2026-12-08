# frozen_string_literal: true

require 'net/http'
require 'uri'

module Payments
  module Dotpay
    # Read-only client for the operations endpoints of the legacy Dotpay seller API (served by Przelewy24 since
    # 2023-10-26). Lists are oldest first, 100 per page (`page` parameter), and ignore date filters.
    # Unlike the older request classes it verifies the TLS certificate, and it only sends the credentials to the
    # two official hosts.
    class OperationsClient
      include Dry::Monads[:result]

      PAGE_SIZE = 100
      ALLOWED_HOSTS = %w[ssl.dotpay.pl dproxy.przelewy24.pl].freeze

      def initialize(base_url: Rails.application.secrets.dotpay_base_url, login: Rails.application.secrets.dotpay_login,
                     password: Rails.application.secrets.dotpay_password, open_timeout: 10, read_timeout: 30)
        @base_url = base_url.to_s
        @login = login
        @password = password
        @open_timeout = open_timeout
        @read_timeout = read_timeout
      end

      # Success(count: <all operations of the filter>, results: [<operation hash>, ...]) or
      # Failure([:request_failed | :host_not_allowed, message]). The message never contains credentials.
      def page(account_id:, type:, status: nil, page: 1)
        uri = URI.parse("#{@base_url.chomp('/')}/operations/")
        return Failure([:host_not_allowed, uri.host.to_s]) unless ALLOWED_HOSTS.include?(uri.host)

        uri.query = URI.encode_www_form({ account_id: account_id, type: type, status: status, format: 'json', page: page }.compact)
        body = get(uri)
        Success(count: body.fetch('count').to_i, results: body.fetch('results'))
      rescue RequestError => e
        Failure([:request_failed, e.message])
      rescue JSON::ParserError, KeyError
        Failure([:request_failed, 'unexpected response'])
      rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError => e
        Failure([:request_failed, e.class.name])
      end

      class RequestError < StandardError; end

      private

      def get(uri)
        request = Net::HTTP::Get.new(uri.request_uri, 'Accept' => 'application/json')
        request.basic_auth(@login, @password)
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, verify_mode: OpenSSL::SSL::VERIFY_PEER,
                                                       open_timeout: @open_timeout, read_timeout: @read_timeout) do |http|
          http.request(request)
        end
        raise RequestError, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body)
      end
    end
  end
end
