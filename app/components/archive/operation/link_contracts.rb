# frozen_string_literal: true

module Archive
  module Operation
    # Sets which settlement contracts (rozliczenia) a document is linked to: the given list replaces the current
    # one. Links that stay are kept as they are. An empty list unlinks everything; a missing list (nil) is refused,
    # so a forgotten parameter cannot wipe the links. The settlement contracts are never changed.
    #
    # Success(contracts) or Failure(:invalid_ids) / Failure(:trashed) / Failure([:unknown_contracts, ids])
    class LinkContracts
      include Dry::Monads[:result]

      def call(document:, contract_ids:)
        ids = parse(contract_ids)
        return Failure(:invalid_ids) if ids.nil?

        document.with_lock { relink(document, ids) }
      end

      private

      def parse(contract_ids)
        return if contract_ids.nil?

        values = Array(contract_ids).map { |value| value.to_s.strip }.reject(&:empty?)
        values.map(&:to_i).uniq if values.all? { |value| value.match?(/\A\d+\z/) }
      end

      def relink(document, ids)
        return Failure(:trashed) if document.trashed?

        missing = ids - Settlement::ContractRecord.where(id: ids).pluck(:id)
        return Failure([:unknown_contracts, missing]) if missing.any?

        sync_links(document, ids)
        Success(document.contracts.reset.order(:id).to_a)
      end

      def sync_links(document, ids)
        current = document.document_contracts.pluck(:contract_id)
        document.document_contracts.where(contract_id: current - ids).destroy_all
        (ids - current).each { |id| document.document_contracts.create!(contract_id: id) }
      end
    end
  end
end
