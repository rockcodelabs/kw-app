# frozen_string_literal: true

FactoryBot.define do
  factory :archive_document, class: 'Archive::DocumentRecord' do
    association :created_by, factory: :user
    sequence(:title) { |n| "Dokument #{n}" }

    trait :agreement do
      kind { :agreement }
    end

    trait :letter do
      kind { :letter }
    end

    trait :trashed do
      deleted_at { Time.current }
    end

    trait :with_contractor do
      association :contractor, factory: :settlement_contractor
    end

    trait :with_member do
      association :member, factory: :user
    end
  end

  factory :archive_page, class: 'Archive::PageRecord' do
    association :document, factory: :archive_document
    file { Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/archive_page.jpg').to_s, 'image/jpeg') }
    sequence(:position) { |n| n }
  end

  factory :archive_document_contract, class: 'Archive::DocumentContractRecord' do
    association :document, factory: :archive_document
    association :contract, factory: :settlement_contract
  end
end
