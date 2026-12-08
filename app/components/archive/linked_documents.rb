# frozen_string_literal: true

module Archive
  # The archive documents shown on the settlement contract page and on the contractor page (read-only lists).
  # Only what the person may open: the active documents their Ability allows, newest document date first.
  module LinkedDocuments
    module_function

    def for_contract(contract, ability)
      scope(ability).where(id: contract.archive_document_contracts.select(:document_id))
    end

    def for_contractor(contractor, ability)
      scope(ability).where(contractor_id: contractor.id)
    end

    def scope(ability)
      Archive::DocumentRecord.accessible_by(ability).active.order(Arel.sql(Archive::Search::ORDER))
    end
  end
end
