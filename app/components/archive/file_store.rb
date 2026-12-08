# frozen_string_literal: true

require 'excon'

module Archive
  # Reads the stored file of an archive page for the authorized download endpoint.
  #
  # `uploader.file.read` and `uploader.url` do not work for files in the private container (empty body / bare key),
  # so the cloud object is fetched by key with its own connection. `directories.new` (no request) instead of
  # `directories.get` avoids listing the whole container. The connection (a login to the storage) is kept per
  # process and reused, so a list with 20 thumbnails is not 20 logins; it is dropped after a storage error.
  class FileStore
    include Dry::Monads[:result]

    STORAGE_ERRORS = [Excon::Error, Fog::Errors::Error, Timeout::Error, SocketError, SystemCallError].freeze
    CONNECTIONS_LOCK = Mutex.new

    class << self
      def connection_for(credentials)
        CONNECTIONS_LOCK.synchronize { connections[credentials] ||= ::Fog::Storage.new(credentials) }
      end

      def reset_connections!
        CONNECTIONS_LOCK.synchronize { connections.clear }
      end

      private

      def connections
        @connections ||= {}
      end
    end

    # version: nil for the original, :thumb for the thumbnail (images only; PDFs fall back to the original).
    # Success(data:, content_type:, filename:) or Failure(:not_found) / Failure(:storage_error)
    def read(page, version: nil)
      candidates(page.file, version).each do |uploader|
        data = fetch(uploader)
        return success(uploader.file, data) unless data.nil?
      end
      Failure(:not_found)
    rescue *STORAGE_ERRORS
      self.class.reset_connections!
      Failure(:storage_error)
    end

    private

    # The requested version first, then the original. Whether a file is there is decided by fetching it: a CarrierWave
    # Fog file answers `present?` with false unless its size is known, which hid every stored page on staging.
    def candidates(uploader, version)
      [versioned(uploader, version), uploader].compact.select(&:file)
    end

    def versioned(uploader, version)
      return if version.blank?

      uploader.versions[version.to_sym]
    end

    def success(stored, data)
      Success(data: data, content_type: content_type_of(stored.path), filename: File.basename(stored.path))
    end

    def fetch(uploader)
      file = uploader.file
      return fetch_remote(uploader, file) if file.is_a?(CarrierWave::Storage::Fog::File)

      file.exists? ? file.read : nil
    end

    def fetch_remote(uploader, file)
      connection = self.class.connection_for(uploader.fog_credentials)
      connection.directories.new(key: uploader.fog_directory).files.get(file.path)&.body
    end

    def content_type_of(path)
      Rack::Mime.mime_type(File.extname(path), 'application/octet-stream')
    end
  end
end
