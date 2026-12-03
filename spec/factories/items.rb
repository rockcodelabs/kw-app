# frozen_string_literal: true

FactoryBot.define do
  factory :item, class: 'Db::Item' do
    sequence(:display_name) { |n| "Item #{n}" }
    description { Faker::Lorem.sentence }
    blocked { false }
    owner { 'kw' }
    # `rentable_id` is a plain catalogue number here, not a foreign key.
    rentable_id { nil }

    trait :blocked do
      blocked { true }
    end
    
    trait :kw_owned do
      owner { 'kw' }
    end
    
    trait :snw_owned do
      owner { 'snw' }
    end
    
    trait :sww_owned do
      owner { 'sww' }
    end
    
    trait :instructors_owned do
      owner { 'instructors' }
    end
    
    # Legacy compatibility - matches fixture data
    factory :item_czekan do
      display_name { 'Czekan' }
      description { 'Taki tam' }
      blocked { false }
      owner { 'kw' }
    end
    
    factory :item_raki do
      display_name { 'Raki' }
      description { 'Takie tam' }
      blocked { false }
      owner { 'snw' }
    end
    
    factory :item_raki_blocked do
      display_name { 'Raki 2' }
      description { 'Takie tam' }
      blocked { true }
      owner { 'sww' }
    end
    
    factory :item_raki_instructors do
      display_name { 'Raki 3' }
      description { 'Takie tam' }
      blocked { false }
      owner { 'instructors' }
    end
  end
end