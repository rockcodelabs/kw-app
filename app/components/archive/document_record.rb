# frozen_string_literal: true

# == Schema Information
#
# Table name: archive_documents
#
#  id                :bigint           not null, primary key
#  author            :string
#  counterparty_name :string
#  deleted_at        :datetime
#  document_date     :date
#  external_number   :string
#  internal_number   :string
#  kind              :integer
#  title             :string
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  contractor_id     :bigint
#  created_by_id     :integer
#  user_id           :integer
#
# Indexes
#
#  index_archive_documents_on_contractor_id  (contractor_id)
#  index_archive_documents_on_created_by_id  (created_by_id)
#  index_archive_documents_on_deleted_at     (deleted_at)
#  index_archive_documents_on_document_date  (document_date)
#  index_archive_documents_on_user_id        (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (contractor_id => contractors.id) ON DELETE => nullify
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#
module Archive
  # An agreement (umowa) or a letter (pismo) kept in the club archive, see docs/DOCUMENT_ARCHIVE_PLAN.md.
  #
  # Everything is optional so a document can be saved straight after taking photos. It links to a contractor OR a
  # club member (`member`, column `user_id`), never both (also a database check constraint). `counterparty_name`
  # is a text hint (for example read from the scan), not a link.
  class DocumentRecord < ActiveRecord::Base
    self.table_name = 'archive_documents'

    # Timestamps are left out: PaperTrail 16 loads `object_changes` with a safe YAML loader and the app has no
    # permitted classes configured, so a changeset holding a TimeWithZone comes back empty.
    has_paper_trail ignore: %i[created_at updated_at]

    belongs_to :contractor, class_name: 'Settlement::ContractorRecord', optional: true
    belongs_to :member, class_name: 'Db::User', foreign_key: :user_id, optional: true
    belongs_to :created_by, class_name: 'Db::User', optional: true

    has_many :pages, -> { order(:position, :id) }, class_name: 'Archive::PageRecord', foreign_key: :document_id,
                                                   inverse_of: :document, dependent: :destroy
    has_many :document_contracts, class_name: 'Archive::DocumentContractRecord', foreign_key: :document_id,
                                  inverse_of: :document, dependent: :destroy
    has_many :contracts, through: :document_contracts, class_name: 'Settlement::ContractRecord'

    enum kind: { agreement: 0, letter: 1 }

    KIND_LABELS = { 'agreement' => 'Umowa', 'letter' => 'Pismo' }.freeze
    NO_KIND_LABEL = 'Rodzaj nie ustawiony'

    scope :active, -> { where(deleted_at: nil) }
    scope :trashed, -> { where.not(deleted_at: nil) }
    scope :unlinked, -> { where(contractor_id: nil, user_id: nil) }

    validate :single_counterparty

    def trashed?
      deleted_at.present?
    end

    def kind_label
      KIND_LABELS.fetch(kind, NO_KIND_LABEL)
    end

    # Closes gaps and duplicates in the page numbers: 1..n in the current order. Skips callbacks, so the stored
    # files are not touched.
    def renumber_pages!
      pages.reload.each_with_index do |page, index|
        page.update_columns(position: index + 1) unless page.position == index + 1
      end
    end

    def counterparty
      contractor || member
    end

    private

    def single_counterparty
      return unless contractor.present? && member.present?

      errors.add(:base, 'Dokument może być powiązany z kontrahentem albo z członkiem, nie z obojgiem')
    end
  end
end
