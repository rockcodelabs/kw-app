# frozen_string_literal: true

# == Schema Information
#
# Table name: library_region_countries
#
#  id         :bigint           not null, primary key
#  country    :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  region_id  :bigint           not null
#
module Library
  # One country of a region (shelf). `country` is a Library::Catalog::COUNTRIES name and is unique across
  # all regions; the rule and its messages live in Library::RegionRecord.
  class RegionCountryRecord < ActiveRecord::Base
    self.table_name = 'library_region_countries'

    belongs_to :region, class_name: 'Library::RegionRecord', foreign_key: :region_id, inverse_of: :region_countries

    validates :country, presence: true
  end
end
