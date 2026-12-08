# frozen_string_literal: true

module Archive
  # How a settlement contract is named in the archive: its number as printed ("12/2026"), or its title when it has no
  # number or period (an old or incomplete record).
  module ContractLabel
    NO_NUMBER = 'Rozliczenie bez numeru'

    module_function

    def call(contract)
      return contract.number if contract.internal_number && contract.period_date

      contract.title.to_s.strip.presence || NO_NUMBER
    end
  end
end
