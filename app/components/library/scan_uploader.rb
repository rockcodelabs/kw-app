# frozen_string_literal: true

module Library
  class ScanUploader < ApplicationUploader
    include CarrierWave::MiniMagick

    if Rails.env.test?
      storage :file
      self.root = Rails.root.join('tmp/test_uploads')
    end

    process resize_to_limit: [2000, 2000]

    version :thumb do
      process resize_to_fill: [180, 180]
    end

    version :card do
      process resize_to_limit: [400, 400]
    end

    def store_dir
      "library/scans/#{model.id}"
    end

    def extension_allowlist
      %w[jpg jpeg png webp]
    end

    def content_type_allowlist
      [/\Aimage\/(?:jpeg|png|webp)\z/]
    end
  end
end
