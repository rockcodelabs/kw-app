# frozen_string_literal: true

module Library
  module Regions
    module Operation
      # Loads the starting list of shelves (regions) of the library, see docs/LIBRARY_REGIONS_PLAN.md (decision 9).
      #
      # - Dry run by default: with `apply: false` it only builds and returns the plan, nothing is written.
      # - Idempotent and gentle: a shelf is found by name (case ignored). An existing one is only completed with
      #   countries it does not have and that no other shelf holds; nothing is renamed, removed or moved.
      # - A shelf whose number belongs to a shelf with another name is reported as a conflict and skipped.
      # - A country that sits on another shelf is skipped and reported with the name of that shelf.
      # - All writes happen in one transaction (all or nothing). Books are never touched.
      class Seed
        include Dry::Monads[:result]

        # [shelf number, name, countries]. Countries come from Library::Catalog::COUNTRIES.
        SHELVES = [
          [1, 'Włochy, Hiszpania, Portugalia, Andora', %w[Włochy Hiszpania Portugalia Andora]],
          [2, 'Polska', %w[Polska]],
          [3, 'Słowacja i Czechy', %w[Słowacja Czechy]],
          [4, 'Bałkany', ['Serbia', 'Bośnia i Hercegowina', 'Rumunia', 'Chorwacja', 'Bułgaria', 'Albania']],
          [5, 'Francja, Niemcy, Austria, Szwajcaria', %w[Francja Niemcy Austria Szwajcaria]],
          [6, 'Grecja, Cypr, Turcja, Malta', %w[Grecja Cypr Turcja Malta]],
          [7, 'Skandynawia', %w[Norwegia Szwecja Dania Finlandia]],
          [8, 'Afryka', %w[Maroko Tanzania Kenia]],
          [9, 'Ameryka Północna i Południowa', %w[Peru Boliwia Argentyna Chile Ekwador Meksyk USA Kanada]],
          [10, 'Azja', %w[Nepal Indie Pakistan Chiny Kirgistan Kazachstan Jordania]],
          [11, 'Różne', []]
        ].map(&:freeze).freeze

        # @param apply [Boolean] false (default) = dry run, true = write
        # @return [Dry::Monads::Result] Success(Hash with counts and per shelf rows) or Failure(Hash)
        def call(apply: false)
          owners = country_owners
          rows = SHELVES.map { |number, name, countries| plan_shelf(number, name, countries, owners) }
          write(rows) if apply

          Success(summary(rows, applied: apply))
        rescue ActiveRecord::ActiveRecordError => e
          Failure(error: e.class.name, message: e.message)
        end

        private

        # { 'Serbia' => 'Bałkany' } for every country that already sits on a shelf.
        def country_owners
          RegionCountryRecord.includes(:region).to_h { |record| [record.country, record.region.name] }
        end

        def plan_shelf(number, name, countries, owners)
          existing = RegionRecord.includes(:region_countries).find_by('LOWER(name) = ?', name.downcase)
          clash = existing ? nil : RegionRecord.find_by(shelf_number: number)
          return conflict_row(number, name, clash) if clash

          held = existing ? existing.countries : []
          wanted = countries - held
          skipped = wanted.select { |country| owners.key?(country) }.to_h { |country| [country, owners.fetch(country)] }
          add = (wanted - skipped.keys).sort_by { |country| Catalog::COUNTRIES.index(country) }

          { number: number, name: name, action: action_for(existing, add), add: add, skipped: skipped,
            clash_with: nil, region_id: existing&.id }
        end

        def conflict_row(number, name, clash)
          { number: number, name: name, action: :conflict, add: [], skipped: {}, clash_with: clash.name, region_id: nil }
        end

        def action_for(existing, add)
          return :create unless existing

          add.any? ? :complete : :unchanged
        end

        def write(rows)
          ActiveRecord::Base.transaction do
            rows.each do |row|
              case row[:action]
              when :create
                RegionRecord.create!(name: row[:name], shelf_number: row[:number], countries: row[:add])
              when :complete
                region = RegionRecord.find(row[:region_id])
                region.update!(countries: region.countries + row[:add])
              end
            end
          end
        end

        def summary(rows, applied:)
          counts = rows.map { |row| row[:action] }.tally
          { applied: applied, shelves: rows,
            created: counts.fetch(:create, 0), completed: counts.fetch(:complete, 0),
            unchanged: counts.fetch(:unchanged, 0), conflicts: counts.fetch(:conflict, 0) }
        end
      end
    end
  end
end
