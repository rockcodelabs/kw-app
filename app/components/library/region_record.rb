# frozen_string_literal: true

# == Schema Information
#
# Table name: library_regions
#
#  id           :bigint           not null, primary key
#  name         :string           not null
#  shelf_number :integer          not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#
module Library
  # A physical shelf of the library: guides are put back on the shelf of their region
  # (see docs/LIBRARY_REGIONS_PLAN.md). A region groups catalog countries and a country is in at most one
  # region (enforced here with a readable message and by a unique index in the database).
  class RegionRecord < ActiveRecord::Base
    self.table_name = 'library_regions'

    # Declared first so that destroying a region with books is refused before its countries are deleted.
    has_many :items, class_name: 'Library::ItemRecord', foreign_key: :region_id,
                     inverse_of: :shelf, dependent: :restrict_with_error
    has_many :region_countries, class_name: 'Library::RegionCountryRecord', foreign_key: :region_id,
                                inverse_of: :region, dependent: :destroy, autosave: true

    validates :name, presence: { message: 'nie może być puste' },
                     uniqueness: { case_sensitive: false, message: 'jest już używana przez inny region' }
    validates :shelf_number, presence: { message: 'nie może być pusty' },
                             numericality: { only_integer: true, greater_than: 0, allow_nil: true,
                                             message: 'musi być dodatnią liczbą całkowitą' },
                             uniqueness: { message: 'jest już używany przez inny region' }
    validate :countries_in_catalog_and_free

    scope :ordered, -> { order(:shelf_number, :id) }

    # "Półka 4 · Bałkany"
    def label
      "Półka #{shelf_number} · #{name}"
    end

    # Country names in catalog order. Includes unsaved changes made with #countries=.
    def countries
      order = Catalog.countries
      region_countries.reject(&:marked_for_destruction?).map(&:country)
                      .sort_by { |name| order.index(name) || order.size }
    end

    # Replaces the countries (blank values and duplicates are dropped). Saved with the region.
    def countries=(names)
      wanted = Array(names).compact_blank.uniq
      current = region_countries.to_a
      current.each { |record| record.mark_for_destruction unless wanted.include?(record.country) }
      kept = current.reject(&:marked_for_destruction?).map(&:country)
      (wanted - kept).each { |name| region_countries.build(country: name) }
    end

    private

    def countries_in_catalog_and_free
      names = countries
      unknown = names - Catalog.countries
      errors.add(:countries, "zawiera nieznane kraje: #{unknown.join(', ')}") if unknown.any?

      Library::RegionCountryRecord.includes(:region).where(country: names).where.not(region_id: id).find_each do |taken|
        errors.add(:countries, "Kraj #{taken.country} jest już w regionie #{taken.region.name}")
      end
    end
  end
end
