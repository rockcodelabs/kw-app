# frozen_string_literal: true

# == Schema Information
#
# Table name: library_items
#
#  id               :bigint           not null, primary key
#  attachments      :string
#  autors           :string
#  countries        :text             default([]), not null, is an Array
#  description      :text
#  disciplines      :text             default([]), not null, is an Array
#  doc_type         :integer
#  edition_info     :string
#  label_printed_at :datetime
#  label_status     :integer          default("unknown"), not null
#  flag_needed      :boolean          default(FALSE), not null
#  number           :string
#  original_title   :string
#  publishment_at   :date
#  publisher        :string
#  reading_room     :boolean          default(FALSE), not null
#  region_id        :bigint
#  slug             :string           not null
#  title            :string
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  area_id          :integer
#  item_id          :integer
#
module Library
  # Catalog entry for a physical book, magazine or guide. `item_id` is the library number
  # written on the book (not unique yet, see docs/LIBRARY_INVENTORY_PLAN.md step 18).
  # `title` is the Polish title; `autors` holds place and year, not authors (see `edition_info`).
  class ItemRecord < ActiveRecord::Base
    extend FriendlyId
    include PgSearch::Model
    self.table_name = 'library_items'

    enum doc_type: [:book, :magazine, :guide]

    mount_uploaders :attachments, Library::AttachmentUploader
    serialize :attachments, JSON

    friendly_id :title, use: :slugged

    has_many :item_authors, class_name: '::Library::ItemAuthorsRecord', foreign_key: :item_id
    has_many :authors, class_name: '::Library::AuthorRecord', through: :item_authors, foreign_key: :author_id, dependent: :destroy

    has_many :library_item_reservations, class_name: '::Library::ItemReservationRecord', foreign_key: :item_id
    has_many :library_reservators, class_name: '::Db::User', through: :library_item_reservations, foreign_key: :user_id, dependent: :destroy, source: :user

    has_many :item_tags, class_name: '::Library::ItemTagsRecord', foreign_key: :item_id
    has_many :tags, class_name: '::Library::TagRecord', through: :item_tags, foreign_key: :tag_id, dependent: :destroy

    has_many :scans, -> { order(:position, :id) }, class_name: 'Library::ScanRecord',
                                                  foreign_key: :item_id, dependent: :destroy
    has_many :inventory_checks, class_name: 'Library::InventoryCheckRecord',
                                foreign_key: :item_id, dependent: :destroy

    # The shelf (region) the item goes back to (only guides have one, see docs/LIBRARY_REGIONS_PLAN.md). Named
    # `shelf` because a region is a physical shelf and `region` was a free-text column of this table before.
    belongs_to :shelf, class_name: 'Library::RegionRecord', foreign_key: :region_id,
                       inverse_of: :items, optional: true

    # Member search (see Library::Search::Query): words may be partial (prefix), accents are ignored and the
    # titles tolerate typos. `simple` dictionary because PostgreSQL ships no Polish stemming. The arrays
    # (countries, disciplines) are searched as text.
    pg_search_scope :text_search,
                    against: { title: 'A', original_title: 'A', publisher: 'B', countries: 'B',
                               disciplines: 'B', description: 'C' },
                    associated_against: { authors: :name, tags: :name, shelf: :name },
                    using: { tsearch: { prefix: true, dictionary: 'simple' },
                             trigram: { only: %i[title original_title] } },
                    ignoring: :accents

    before_validation :remove_blank_catalog_values

    validates :title, presence: { message: 'nie może być puste' }
    validate :disciplines_in_catalog
    validate :countries_in_catalog
    validate :shelf_for_new_guides, on: :create

    # Items whose library number is used more than once (302-305 and 1071 on production).
    def self.duplicated_numbers
      where(item_id: unscoped.where.not(item_id: nil).group(:item_id).having('COUNT(*) > 1').select(:item_id))
    end

    def self.next_number
      (maximum(:item_id) || 0) + 1
    end

    # Books that have the given country (exact catalog name). Exposed to Ransack for the member filter.
    scope :with_country, ->(name) { where("#{quoted_table_name}.countries @> ARRAY[?]::text[]", name.to_s) }

    def self.ransackable_scopes(_auth_object = nil)
      %i[with_country with_region]
    end

    # Ransack turns the values 1, "1", true... into `true` and then calls a scope without its argument, which
    # would break the filter of the shelf with id 1. A region id is never a boolean, so it is passed as is.
    def self.ransackable_scopes_skip_sanitize_args
      %i[with_region]
    end

    # Items on the shelf with the given region id. Exposed to Ransack for the member filter.
    scope :with_region, ->(region_id) { where(region_id: region_id) }

    # All shelves (also the empty ones) as [region, number of items] in shelf order (one query).
    def self.region_options
      Library::RegionRecord.ordered.left_joins(:items).group('library_regions.id')
                           .select('library_regions.*, COUNT(library_items.id) AS items_count')
                           .map { |region| [region, region.items_count] }
    end

    # Countries that at least one book has, as [name, number of books] in catalog order (one query).
    # Names outside the catalog (legacy data) are ignored.
    def self.country_options
      used = country_counts
      Catalog.countries.select { |name| used.key?(name) }.map { |name| [name, used.fetch(name)] }
    end

    # { 'Polska' => 12, ... }: books per country name, a book counted once per country.
    def self.country_counts
      connection.select_rows(<<~SQL.squish).to_h { |name, count| [name, count.to_i] }
        SELECT country, COUNT(*) FROM (
          SELECT DISTINCT id, unnest(countries) AS country FROM #{quoted_table_name}
        ) AS book_countries GROUP BY country
      SQL
    end
    private_class_method :country_counts

    # Shown as buttons until the data says which countries are really used.
    DEFAULT_FREQUENT_COUNTRIES = %w[
      Polska Słowacja Czechy Austria Niemcy Szwajcaria Włochy Francja Hiszpania Słowenia
    ].freeze

    # Catalog countries ordered by the number of books that use them (ties: catalog order), padded with
    # DEFAULT_FREQUENT_COUNTRIES and then the rest of the catalog, so it always returns exactly `limit` names
    # (as long as the catalog is that big). Names outside the catalog (legacy data) are ignored.
    def self.frequent_countries(limit = 10)
      used = country_counts
      by_use = Catalog.countries.select { |name| used.key?(name) }
                                 .sort_by.with_index { |name, index| [-used.fetch(name), index] }

      (by_use + DEFAULT_FREQUENT_COUNTRIES + Catalog.countries).uniq.first(limit)
    end

    def on_place?
      !library_item_reservations.where(back_at: nil).any?
    end

    # The photo shown in lists: the cover, else the first scan. Works on the loaded `scans`, so
    # `includes(:scans)` avoids one query per row.
    def cover_scan
      scans.find(&:kind_cover?) || scans.first
    end

    # All scans for the member detail page: the cover first, then the others in their order.
    def gallery_scans
      scans.sort_by.with_index { |scan, index| [scan.kind_cover? ? 0 : 1, index] }
    end

    CoverImage = Struct.new(:small_url, :full_url)

    # What a list row shows: the cover scan (400 px version, click opens the original), else the first legacy
    # image attachment (thumbnail). nil when the book has no photo. Does no network call.
    def cover_image
      scan = cover_scan
      return CoverImage.new(scan.image.card.url, scan.image.url) if scan

      legacy = Array(attachments).find { |file| legacy_image?(file) }
      CoverImage.new(legacy.thumb.url, legacy.url) if legacy
    end

    def authors_names=(ids)
      self.author_ids = ids
    end
    attr_reader :authors_names

    private

    # By extension (no file read), and only when the thumbnail version exists.
    def legacy_image?(file)
      extension = File.extname(file.path.to_s).delete('.').downcase
      ApplicationUploader::IMAGE_EXTENSIONS.include?(extension) && file.thumb.url.present?
    end

    # Multi-selects submit an empty string, drop it before validating.
    def remove_blank_catalog_values
      self.disciplines = Array(disciplines).compact_blank
      self.countries = Array(countries).compact_blank
    end

    def disciplines_in_catalog
      invalid = disciplines - Catalog::DISCIPLINES
      errors.add(:disciplines, "zawiera nieznane rodzaje: #{invalid.join(', ')}") if invalid.any?
    end

    def countries_in_catalog
      invalid = countries - Catalog.countries
      errors.add(:countries, "zawiera nieznane kraje: #{invalid.join(', ')}") if invalid.any?
    end

    # Only guides have a shelf, and the shelf must exist. Checked for new items only, so editing an old item
    # (for example changing its type) is never blocked by it; later changes go through UpdateRegion.
    def shelf_for_new_guides
      return if region_id.blank?

      if !guide?
        errors.add(:base, 'Półkę ma tylko przewodnik')
      elsif shelf.nil?
        errors.add(:base, 'Wybierz półkę z listy')
      end
    end
  end
end
