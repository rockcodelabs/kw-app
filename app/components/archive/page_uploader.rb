# frozen_string_literal: true

module Archive
  # The stored file of one archive page (a phone photo or a PDF).
  #
  # Scans of agreements and letters are sensitive, so unlike the other uploaders:
  # - on staging and production they go to a separate, private container (no public URL, no public listing) and
  #   are only reachable through an authorized controller (Archive::FileStore, see docs/DOCUMENT_ARCHIVE_PLAN.md 4.3);
  # - the stored name is random, the original file name is not kept;
  # - phone photos are straightened (EXIF orientation), converted to JPEG (also iPhone HEIC), shrunk and stripped of
  #   all metadata, including the GPS location. PDFs are stored untouched.
  class PageUploader < ApplicationUploader
    include CarrierWave::MiniMagick

    MAX_SIZE = 15.megabytes
    MAX_SIDE = 3000
    PRIVATE_ENVIRONMENTS = %w[staging production].freeze

    def self.private_container(environment)
      "kw-app-cloud-private-#{environment}"
    end

    # Cloud container on staging and production, local disk (outside public/) everywhere else.
    def self.configure_storage(environment)
      if PRIVATE_ENVIRONMENTS.include?(environment.to_s)
        storage :fog
        self.fog_public = false
        self.fog_directory = private_container(environment)
      else
        storage :file
        self.root = Rails.root.join(environment.to_s == 'test' ? 'tmp/test_uploads' : 'tmp/archive_uploads')
      end
    end

    configure_storage(Rails.env)

    process :normalize_photo, if: :image?

    version :thumb, if: :image? do
      process resize_to_fill: [180, 180]
    end

    def store_dir
      "archive/pages/#{model.id}"
    end

    def extension_allowlist
      %w[jpg jpeg png webp heic heif pdf]
    end

    def content_type_allowlist
      [%r{\Aimage/(?:jpeg|png|webp|heic|heif)\z}, %r{\Aapplication/pdf\z}]
    end

    def size_range
      1..MAX_SIZE
    end

    # The inherited callback receives no file after storing (CarrierWave 3) and only logs an error; the model
    # sets its content_type itself (PageRecord#store_content_type).
    def save_content_type_to_model(_file); end

    # Not guarded by `original_filename`: CarrierWave 3 also asks for the name after the file was stored.
    def filename
      "#{secure_token}#{pdf? ? '.pdf' : '.jpg'}"
    end

    protected

    # Phone photos: apply the EXIF rotation first (Tesseract and the AI ignore the tag), then convert to JPEG (also
    # iPhone HEIC), limit the size and drop all metadata (GPS location, device, comments).
    def normalize_photo
      minimagick! do |builder|
        builder.auto_orient.convert('jpg').resize_to_limit(MAX_SIDE, MAX_SIDE).saver(quality: 88, strip: true)
      end
    end

    # A cloud file that is loaded again (to show or delete the page) knows no content type, so a stored page is
    # judged by its key like `pdf?` does: only a PDF is not an image. Without this the thumbnail was never read and
    # never deleted.
    def image?(new_file)
      return !File.extname(new_file.path).casecmp?('.pdf') if new_file.is_a?(CarrierWave::Storage::Fog::File)

      new_file.content_type.to_s.start_with?('image/')
    end

    private

    def pdf?
      # Judged by what the file is, not by the name the client gave it. A stored cloud file is checked by its key,
      # which avoids a request to the storage.
      return File.extname(file.path).casecmp?('.pdf') if file.is_a?(CarrierWave::Storage::Fog::File)

      file.respond_to?(:content_type) && file.content_type == 'application/pdf'
    end

    def secure_token
      variable = :"@#{mounted_as}_secure_token"
      model.instance_variable_get(variable) || model.instance_variable_set(variable, SecureRandom.uuid)
    end
  end
end
