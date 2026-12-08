# frozen_string_literal: true

# Document archive: agreements (umowy) and letters (pisma), see docs/DOCUMENT_ARCHIVE_PLAN.md section 4.2.
#
# - A document links to a contractor OR a club member, never both (check constraint). Both links are optional and
#   are set to NULL when the contractor or member is deleted, so the document survives as "bez powiązania".
# - Pages (files) have a plain foreign key on purpose, no ON DELETE CASCADE: they are removed by the application
#   (CarrierWave deletes the stored file in a callback that a database cascade would skip).
# - The join table to settlement contracts only holds links, so it cascades.
class CreateArchiveDocuments < ActiveRecord::Migration[7.0]
  def change
    create_table :archive_documents do |t|
      t.integer :kind
      t.string :title
      t.string :author
      t.string :counterparty_name
      t.string :internal_number
      t.string :external_number
      t.date :document_date
      t.references :contractor, type: :bigint, index: true,
                                foreign_key: { to_table: :contractors, on_delete: :nullify }
      t.references :user, type: :integer, index: true, foreign_key: { on_delete: :nullify }
      t.references :created_by, type: :integer, index: true,
                                foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :deleted_at
      t.timestamps
    end
    add_index :archive_documents, :document_date
    add_index :archive_documents, :deleted_at
    add_check_constraint :archive_documents, 'contractor_id IS NULL OR user_id IS NULL',
                         name: 'archive_documents_one_counterparty'

    create_table :archive_document_pages do |t|
      t.references :document, null: false, index: false, foreign_key: { to_table: :archive_documents }
      t.string :file, null: false
      t.integer :position, null: false, default: 0
      t.string :content_type
      t.integer :ocr_status, null: false, default: 0
      t.text :ocr_text
      t.timestamps
    end
    add_index :archive_document_pages, %i[document_id position]

    create_table :archive_document_contracts do |t|
      t.references :document, null: false, index: false,
                              foreign_key: { to_table: :archive_documents, on_delete: :cascade }
      t.references :contract, null: false, index: true,
                              foreign_key: { to_table: :contracts, on_delete: :cascade }
      t.timestamps
    end
    add_index :archive_document_contracts, %i[document_id contract_id], unique: true
  end
end
