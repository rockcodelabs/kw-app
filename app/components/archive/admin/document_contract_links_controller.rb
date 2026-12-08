# frozen_string_literal: true

module Archive
  module Admin
    # Links one settlement contract to a document, or unlinks one. Only contracts the person may read (Ability) can be
    # linked or unlinked, and the links to contracts they may not read are never touched: the new list is the current
    # links plus or minus the one contract. The answer is the same whether a contract does not exist or may not be
    # read, so it cannot be used to find out which contracts exist.
    class DocumentContractLinksController < ::Admin::BaseController
      include FailureMessages

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_document

      def update
        contract = readable_contract
        return back(alert: NO_CONTRACT_ACCESS) unless contract

        result = relink(linked_ids | [contract.id])
        return back(notice: "Powiązano z rozliczeniem #{Archive::ContractLabel.call(contract)}") if result.success?

        back(alert: failure_message(result.failure))
      end

      def destroy
        contract = readable_contract
        return back(alert: NO_CONTRACT_ACCESS) unless contract && linked_ids.include?(contract.id)

        result = relink(linked_ids - [contract.id])
        return back(notice: "Odpięto rozliczenie #{Archive::ContractLabel.call(contract)}") if result.success?

        back(alert: failure_message(result.failure))
      end

      private

      def load_document
        @document = Archive::DocumentRecord.find(params[:document_id])
        authorize! :update, @document
      end

      def readable_contract
        contract = Settlement::ContractRecord.find_by(id: params[:id])
        contract if contract && can?(:read, contract)
      end

      def linked_ids
        @document.document_contracts.pluck(:contract_id)
      end

      def relink(ids)
        Archive::Operation::LinkContracts.new.call(document: @document, contract_ids: ids)
      end

      def back(flash_options)
        redirect_to archive_document_path(@document), status: :see_other, **flash_options
      end
    end
  end
end
