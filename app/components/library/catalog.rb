# frozen_string_literal: true

module Library
  # Fixed lists used to qualify guides (see docs/LIBRARY_INVENTORY_PLAN.md, section 4.0).
  # Values are Polish names stored as is, so they are searchable and need no mapping.
  module Catalog
    DISCIPLINES = %w[
      wspinaczkowy skiturowy trekkingowy alpinistyczny bouldering
      lodowy jaskiniowy ferraty rowerowy inny
    ].freeze

    COUNTRIES = [
      *%w[Polska Słowacja Czechy Austria Niemcy Szwajcaria Włochy Francja Hiszpania Andora Portugalia Słowenia Chorwacja Czarnogóra Serbia],
      'Bośnia i Hercegowina',
      *%w[
        Albania Bułgaria Rumunia Ukraina Grecja Turcja Cypr Malta Gruzja Norwegia Szwecja Dania Finlandia Islandia
        Maroko Tanzania Kenia Nepal Indie Pakistan Chiny Kirgistan Kazachstan Peru Boliwia
        Argentyna Chile Ekwador Meksyk USA Kanada Jordania Antarktyda
      ]
    ].freeze

    # The built-in countries followed by the ones the librarian added (Library::CountryRecord), by name.
    def self.countries
      COUNTRIES + (CountryRecord.names - COUNTRIES)
    end
  end
end
