# frozen_string_literal: true

# == Schema Information
#
# Table name: archive_document_pages
#
#  id           :bigint           not null, primary key
#  content_type :string
#  file         :string           not null
#  ocr_status   :integer          default("pending"), not null
#  ocr_text     :text
#  position     :integer          default(0), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  document_id  :bigint           not null
#
# Indexes
#
#  index_archive_document_pages_on_document_id_and_position  (document_id,position)
#
# Foreign Keys
#
#  fk_rails_...  (document_id => archive_documents.id)
#
module Archive
  # One page (a photo or a PDF) of an archive document. At most MAX_PER_DOCUMENT per document.
  # `file` is the mounted, private Archive::PageUploader; read it only through Archive::FileStore.
  class PageRecord < ActiveRecord::Base
    MAX_PER_DOCUMENT = 20

    self.table_name = 'archive_document_pages'

    mount_uploader :file, Archive::PageUploader

    belongs_to :document, class_name: 'Archive::DocumentRecord', inverse_of: :pages

    # pending: waiting for local OCR, done/failed: OCR finished, skipped: not an image (PDF)
    enum ocr_status: { pending: 0, done: 1, failed: 2, skipped: 3 }, _prefix: :ocr

    OCR_LABELS = {
      'pending' => 'Czytanie tekstu...',
      'done' => 'Tekst odczytany',
      'failed' => 'Nie udało się odczytać tekstu'
    }.freeze

    validates :file, presence: { message: 'nie może być puste' }
    validate :document_page_limit, on: :create
    before_save :store_content_type, if: -> { content_type.blank? && file.present? }
    before_create :skip_ocr_for_pdf
    after_commit :queue_text_reading, on: :create

    # What the page card says about reading the text; nil for a PDF (it is not read).
    def ocr_label
      OCR_LABELS[ocr_status]
    end

    private

    # What the stored file is (image/jpeg after the conversion of photos, application/pdf), read before the upload
    # is stored.
    def store_content_type
      self.content_type = file.file&.content_type
    end

    # A PDF is stored and downloadable but its text is not read (out of scope, see the plan).
    def skip_ocr_for_pdf
      self.ocr_status = :skipped if content_type == 'application/pdf'
    end

    # After the commit, so the job always finds the page. A queue (Redis) that is down must not fail an upload that
    # already succeeded: the page stays pending.
    def queue_text_reading
      return unless ocr_pending?

      Archive::Workers::ExtractPageTextWorker.perform_async(id, 0)
    rescue StandardError => e
      Rails.logger.error("[ExtractPageText] page #{id}: could not queue: #{e.class}: #{e.message}")
    end

    def document_page_limit
      return if document.nil?
      return if document.pages.count < MAX_PER_DOCUMENT

      errors.add(:base, "Możesz dodać maksymalnie #{MAX_PER_DOCUMENT} stron do jednego dokumentu")
    end
  end
end
