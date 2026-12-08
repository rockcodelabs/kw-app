# frozen_string_literal: true

FactoryBot.define do
  factory :settlement_contractor, class: 'Settlement::ContractorRecord' do
    sequence(:name) { |n| "Kontrahent #{n}" }
  end

  # A settlement contract (rozliczenie, "invoice"), not an archive document.
  factory :settlement_contract, class: 'Settlement::ContractRecord' do
    association :creator, factory: :user
    association :contractor, factory: :settlement_contractor
    sequence(:title) { |n| "Rozliczenie #{n}" }
    sequence(:internal_number) { |n| 9000 + n }
    document_number { 'FV/1' }
    document_date { Date.current }
    cost { 100.0 }
    currency_type { :pln }
    document_type { :bill }
    payout_type { :to_contractor }
    period_date { Date.new(Date.current.year, 1, 1) }
  end
end
