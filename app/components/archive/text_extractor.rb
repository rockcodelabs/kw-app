# frozen_string_literal: true

require 'tmpdir'

module Archive
  # Reads the text of a page photo on our own server with Tesseract (Polish), nothing leaves the server. A phone photo
  # is cleaned first (grayscale, straightened, evened out, noise removed, 300 dpi, adaptive threshold): without that a
  # tilted, shadowed photo is nearly unreadable, with it most of the text comes out (docs/DOCUMENT_ARCHIVE_PLAN.md,
  # step 2). The noise removal matters: a large, grainy photo kept Tesseract busy for minutes without it.
  #
  # If a read still takes too long, the page is read once more with a light cleaning (smaller, no threshold), which
  # is fast on every photo seen so far and a little less exact on a shadowed one.
  #
  # The page has already been turned upright, converted to JPEG and stripped of metadata when it was uploaded.
  #
  # Success(text) or Failure(:failed) / Failure(:timeout) / Failure(:not_installed)
  class TextExtractor
    include Dry::Monads[:result]

    CONVERT_TIMEOUT = 30
    OCR_TIMEOUT = 30
    MAX_LENGTH = 100_000
    LANGUAGE = 'pol'
    CLEANING = %w[-colorspace Gray -deskew 40% -normalize -median 3 -resize 2480x -lat 60x60-6%].freeze
    LIGHT_CLEANING = %w[-colorspace Gray -deskew 40% -normalize -resize 1200x].freeze
    CONTROL_CHARACTERS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/
    # Tesseract uses all cores by default; the server has one.
    ENVIRONMENT = { 'OMP_THREAD_LIMIT' => '1' }.freeze

    def initialize(runner: Archive::CommandRunner.new)
      @runner = runner
    end

    def call(data:)
      return Failure(:failed) if data.blank?

      Dir.mktmpdir('archive-ocr') { |dir| read_page(data, dir) }
    rescue Errno::ENOENT
      Failure(:not_installed)
    end

    private

    def read_page(data, dir)
      source = File.join(dir, 'page.jpg')
      File.binwrite(source, data)

      result = attempt(source, dir, CLEANING)
      result = attempt(source, dir, LIGHT_CLEANING) if result == Failure(:timeout)
      result
    end

    def attempt(source, dir, cleaning_options)
      cleaned = File.join(dir, 'cleaned.png')
      cleaning = @runner.call('convert', source, *cleaning_options, cleaned, timeout: CONVERT_TIMEOUT)
      return Failure(:failed) unless cleaning.success?

      result = @runner.call('tesseract', cleaned, 'stdout', '-l', LANGUAGE, '--psm', '3',
                            env: ENVIRONMENT, timeout: OCR_TIMEOUT)
      result.success? ? Success(clean(result.stdout)) : Failure(:failed)
    rescue Archive::CommandRunner::TimeoutError
      Failure(:timeout)
    end

    # Valid UTF-8 without control characters (the database cannot store NUL), one blank line between paragraphs.
    def clean(text)
      text.to_s.dup.force_encoding(Encoding::UTF_8).scrub('').delete("\f").gsub(/\r\n?/, "\n")
          .gsub(CONTROL_CHARACTERS, '').gsub(/\n{3,}/, "\n\n").strip[0, MAX_LENGTH]
    end
  end
end
