# frozen_string_literal: true

module Library
  module Operation
    # Fills the catalog fields that can be worked out from data the library already has (see
    # docs/LIBRARY_INVENTORY_PLAN.md and Library::TitleGuess for the keyword rules):
    #
    # 1. type: a book whose title clearly says guide (or a periodical) becomes a guide (a magazine);
    # 2. guides only: countries from the title, the shelf from the countries, the guide types (disciplines);
    # 3. the publication year from the edition information ("Kraków 2017").
    #
    # Only blanks are filled, a value somebody set is never changed. The shelf of a guide with countries on
    # several shelves is only chosen when Polska is one of them (the Tatra guides: shelf of Polska); otherwise it
    # stays empty. Written with `update_columns`, so `updated_at` (the "newest" order of the member list) and the
    # validations of old rows are not touched. Dry run by default; one transaction; idempotent.
    class BackfillCatalog
      include Dry::Monads[:result]

      FIELDS = %i[doc_type countries region_id disciplines publishment_at].freeze
      SAMPLE_SIZE = 5

      # @return [Dry::Monads::Result] Success(Hash: :items, :changed, :by_field, :samples, :applied) or Failure(Hash)
      def call(apply: false)
        changes = {}
        ActiveRecord::Base.transaction do
          shelves = shelf_by_country
          ItemRecord.order(:id).find_each do |item|
            found = changes_for(item, shelves)
            next if found.empty?

            item.update_columns(found) if apply
            changes[item.id] = found.merge(number: item.item_id, title: item.title)
          end
        end
        Success(summary(changes).merge(applied: apply))
      rescue ActiveRecord::ActiveRecordError => e
        Failure(error: e.class.name, message: e.message)
      end

      private

      def changes_for(item, shelves)
        found = {}
        type = TitleGuess.doc_type(item.title) if item.book?
        found[:doc_type] = ItemRecord.doc_types.fetch(type) if type
        guide = item.guide? || type == 'guide'
        found.merge!(guide_changes(item, shelves)) if guide
        year = TitleGuess.year(item.edition_info) if item.publishment_at.nil?
        found[:publishment_at] = Date.new(year, 1, 1) if year
        found
      end

      def guide_changes(item, shelves)
        found = {}
        countries = item.countries
        if countries.empty?
          countries = TitleGuess.countries(item.title)
          found[:countries] = countries if countries.any?
        end
        shelf = item.region_id.nil? ? shelf_for(countries, shelves) : nil
        found[:region_id] = shelf if shelf
        disciplines = TitleGuess.disciplines(item.title) if item.disciplines.empty?
        found[:disciplines] = disciplines if disciplines.present?
        found
      end

      # { 'Polska' => region id, ... }
      def shelf_by_country
        RegionCountryRecord.pluck(:country, :region_id).to_h
      end

      def shelf_for(countries, shelves)
        ids = countries.filter_map { |country| shelves[country] }.uniq
        return ids.first if ids.size == 1

        ids.size > 1 && countries.include?('Polska') ? shelves['Polska'] : nil
      end

      def summary(changes)
        by_field = FIELDS.to_h { |field| [field, changes.values.count { |row| row.key?(field) }] }
        {
          items: ItemRecord.count,
          changed: changes.size,
          by_field: by_field,
          samples: FIELDS.to_h { |field| [field, sample(changes, field)] }
        }
      end

      def sample(changes, field)
        changes.values.select { |row| row.key?(field) }.first(SAMPLE_SIZE).map do |row|
          "##{row[:number]} #{row[:title].to_s[0, 40]}: #{row[field].inspect}"
        end
      end
    end
  end
end
