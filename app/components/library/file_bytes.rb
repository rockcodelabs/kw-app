# frozen_string_literal: true

require 'faraday'

module Library
  # The bytes of a stored upload. On the remote storage (OVH, fog) `file.read` returns an empty string (CarrierWave
  # only sends a HEAD request), so the file is downloaded from its public URL instead; local disk (tests) reads
  # the file. Returns nil when the file is missing or cannot be downloaded.
  module FileBytes
    TIMEOUT_SECONDS = 20

    module_function

    # @param uploader [CarrierWave::Uploader::Base] a mounted uploader (or one of its versions)
    # @return [String, nil] the binary content
    def read(uploader)
      file = uploader.file
      return if file.nil?
      return file.read if file.is_a?(CarrierWave::SanitizedFile)

      download(uploader.url)
    end

    def download(url)
      return if url.blank?

      response = Faraday.new(request: { timeout: TIMEOUT_SECONDS, open_timeout: 5 }).get(url)
      response.success? ? response.body.to_s.b : nil
    rescue Faraday::Error
      nil
    end
  end
end
