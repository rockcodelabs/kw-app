# frozen_string_literal: true

# == Schema Information
#
# Table name: archive_document_contracts
#
#  id          :bigint           not null, primary key
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  contract_id :bigint           not null
#  document_id :bigint           not null
#
# Indexes
#
#  index_archive_document_contracts_on_contract_id                  (contract_id)
#  index_archive_document_contracts_on_document_id_and_contract_id  (document_id,contract_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (contract_id => contracts.id) ON DELETE => cascade
#  fk_rails_...  (document_id => archive_documents.id) ON DELETE => cascade
#
module Archive
  # Links an archive document to a settlement contract (rozliczenie). Many to many: one agreement can have many
  # settlements, and one settlement can point to an agreement and its annexes.
  class DocumentContractRecord < ActiveRecord::Base
    self.table_name = 'archive_document_contracts'

    belongs_to :document, class_name: 'Archive::DocumentRecord', inverse_of: :document_contracts
    belongs_to :contract, class_name: 'Settlement::ContractRecord'

    validates :contract_id, uniqueness: { scope: :document_id, message: 'jest już powiązany z tym dokumentem' }
  end
end
