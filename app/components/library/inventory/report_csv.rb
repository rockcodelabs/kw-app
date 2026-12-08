# frozen_string_literal: true

require 'csv'

module Library
  module Inventory
    # The inventory report as CSV (one row per book per category), for a spreadsheet. UTF-8 with a BOM so Excel
    # reads the Polish letters. Cells that a spreadsheet would run as a formula are prefixed with an apostrophe.
    class ReportCsv
      CATEGORIES = [
        [:found, 'Znalezione'], [:lent_out, 'Wypożyczone'], [:missing, 'Brakujące'],
        [:duplicates, 'Duplikat numeru'], [:added, 'Dodane w rundzie']
      ].freeze
      HEADER = ['Kategoria', 'Numer', 'Tytuł polski', 'Tytuł oryginalny', 'Autorzy', 'Rodzaj', 'Czytelnia', 'Kraje', 'Półka'].freeze
      TYPES = { 'book' => 'Książka', 'guide' => 'Przewodnik', 'magazine' => 'Czasopismo' }.freeze
      FORMULA_START = /\A[=+\-@\t\r]/

      def initialize(report)
        @report = report
      end

      def call
        "\uFEFF" + CSV.generate(col_sep: ';') do |csv|
          csv << HEADER
          CATEGORIES.each do |key, label|
            @report.fetch(key).each { |item| csv << row(label, item) }
          end
        end
      end

      private

      def row(label, item)
        [label, item.item_id, item.title, item.original_title, item.authors.map(&:name).join(', '),
         TYPES[item.doc_type], item.reading_room ? 'tak' : 'nie', item.countries.join(', '), item.shelf&.label].map { |cell| safe(cell) }
      end

      def safe(cell)
        cell.is_a?(String) && cell.match?(FORMULA_START) ? "'#{cell}" : cell
      end
    end
  end
end
