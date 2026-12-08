# frozen_string_literal: true

require 'tmpdir'

module Archive
  # Reads the text of a page photo on our own server with Tesseract (Polish), nothing leaves the server. A phone photo
  # is cleaned first (grayscale, straightened, evened out, 300 dpi, adaptive threshold): without that a tilted, shadowed
  # photo is nearly unreadable, with it most of the text comes out (docs/DOCUMENT_ARCHIVE_PLAN.md, step 2).
  #
  # The page has already been turned upright, converted to JPEG and stripped of metadata when it was uploaded.
  #
  # Success(text) or Failure(:failed) / Failure(:timeout) / Failure(:not_installed)
  class TextExtractor
    include Dry::Monads[:result]

    CONVERT_TIMEOUT = 30
    OCR_TIMEOUT = 60
    MAX_LENGTH = 100_000
    LANGUAGE = 'pol'
    CLEANING = %w[-colorspace Gray -deskew 40% -normalize -resize 2480x -sharpen 0x1 -lat 60x60-6%].freeze
    CONTROL_CHARACTERS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/
    # Tesseract uses all cores by default; the server has one.
    ENVIRONMENT = { 'OMP_THREAD_LIMIT' => '1' }.freeze

    def initialize(runner: Archive::CommandRunner.new)
      @runner = runner
    end

    def call(data:)
      return Failure(:failed) if data.blank?

      Dir.mktmpdir('archive-ocr') { |dir| read_page(data, dir) }
    rescue Archive::CommandRunner::TimeoutError
      Failure(:timeout)
    rescue Errno::ENOENT
      Failure(:not_installed)
    end

    private

    def read_page(data, dir)
      source = File.join(dir, 'page.jpg')
      cleaned = File.join(dir, 'cleaned.png')
      File.binwrite(source, data)

      cleaning = @runner.call('convert', source, *CLEANING, cleaned, timeout: CONVERT_TIMEOUT)
      return Failure(:failed) unless cleaning.success?

      result = @runner.call('tesseract', cleaned, 'stdout', '-l', LANGUAGE, '--psm', '3',
                            env: ENVIRONMENT, timeout: OCR_TIMEOUT)
      result.success? ? Success(clean(result.stdout)) : Failure(:failed)
    end

    # Valid UTF-8 without control characters (the database cannot store NUL), one blank line between paragraphs.
    def clean(text)
      text.to_s.dup.force_encoding(Encoding::UTF_8).scrub('').delete("\f").gsub(/\r\n?/, "\n")
          .gsub(CONTROL_CHARACTERS, '').gsub(/\n{3,}/, "\n\n").strip[0, MAX_LENGTH]
    end
  end
end
