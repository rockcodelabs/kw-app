# frozen_string_literal: true

module Archive
  # What the counterparty and contracts cards of the document screen show for one person.
  #
  # Settlement contracts are only offered to people who may already read them (Ability): the picker searches
  # `accessible_by`, linked contracts the person may not read are not shown (only counted), and the link actions never
  # touch them (docs/DOCUMENT_ARCHIVE_PLAN.md decision 10 and the answer B for step 11).
  class LinkingPanel
    EMPTY_CHOICES = { contractors: [], members: [] }.freeze
    PARTY_LIMIT = 8

    def initialize(document:, ability:, find_party: nil, find_contract: nil)
      @document = document
      @ability = ability
      @find_party = find_party.to_s.strip
      @find_contract = find_contract.to_s.strip
    end

    attr_reader :find_party, :find_contract

    # Contractors and members that may be the name written on the document; only while nothing is linked and the
    # person is not searching themselves.
    def suggestions
      @suggestions ||= suggest? ? matches(@document.counterparty_name) : EMPTY_CHOICES
    end

    def party_results
      @party_results ||= @find_party.empty? ? EMPTY_CHOICES : matches(@find_party, nip: @find_party)
    end

    def linked_contracts
      @linked_contracts ||= all_linked_contracts.select { |contract| @ability.can?(:read, contract) }
    end

    def hidden_contracts_count
      all_linked_contracts.size - linked_contracts.size
    end

    # "Jeszcze 2 rozliczenia, do których nie masz dostępu", or nil when nothing is hidden.
    def hidden_contracts_text
      count = hidden_contracts_count
      return if count.zero?

      noun = Archive::PolishPlural.call(count, 'rozliczenie, do którego', 'rozliczenia, do których',
                                        'rozliczeń, do których')
      "Jeszcze #{count} #{noun} nie masz dostępu"
    end

    # A person who may read no contract at all has nothing to pick from.
    def contracts_pickable?
      return @contracts_pickable if defined?(@contracts_pickable)

      @contracts_pickable = readable_contracts.exists?
    end

    def contract_results
      return [] if @find_contract.empty?

      @contract_results ||= Archive::ContractSearch.new(readable_contracts).call(@find_contract)
                                                   .where.not(id: all_linked_contracts.map(&:id)).to_a
    end

    private

    def suggest?
      @find_party.empty? && @document.counterparty.nil? && @document.counterparty_name.present?
    end

    def matches(name, nip: nil)
      Archive::Operation::MatchCounterparty.new.call(name: name, nip: nip, limit: PARTY_LIMIT).value!
    end

    def all_linked_contracts
      @all_linked_contracts ||= @document.contracts.preload(:contractor).order(:id).to_a
    end

    def readable_contracts
      Settlement::ContractRecord.accessible_by(@ability)
    end
  end
end
