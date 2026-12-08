# frozen_string_literal: true

module Library
  module Label
    # Maps the Polish country names of Library::Catalog::COUNTRIES (and the countries the librarian added, see
    # Library::CountryRecord) to ISO 3166-1 alpha-2 codes.
    module Flags
      CODES = {
        'Polska' => 'pl',
        'Słowacja' => 'sk',
        'Czechy' => 'cz',
        'Austria' => 'at',
        'Niemcy' => 'de',
        'Szwajcaria' => 'ch',
        'Włochy' => 'it',
        'Francja' => 'fr',
        'Hiszpania' => 'es',
        'Andora' => 'ad',
        'Portugalia' => 'pt',
        'Słowenia' => 'si',
        'Chorwacja' => 'hr',
        'Czarnogóra' => 'me',
        'Serbia' => 'rs',
        'Bośnia i Hercegowina' => 'ba',
        'Albania' => 'al',
        'Bułgaria' => 'bg',
        'Rumunia' => 'ro',
        'Ukraina' => 'ua',
        'Grecja' => 'gr',
        'Turcja' => 'tr',
        'Cypr' => 'cy',
        'Malta' => 'mt',
        'Gruzja' => 'ge',
        'Norwegia' => 'no',
        'Szwecja' => 'se',
        'Dania' => 'dk',
        'Finlandia' => 'fi',
        'Islandia' => 'is',
        'Maroko' => 'ma',
        'Tanzania' => 'tz',
        'Kenia' => 'ke',
        'Nepal' => 'np',
        'Indie' => 'in',
        'Pakistan' => 'pk',
        'Chiny' => 'cn',
        'Kirgistan' => 'kg',
        'Kazachstan' => 'kz',
        'Peru' => 'pe',
        'Boliwia' => 'bo',
        'Argentyna' => 'ar',
        'Chile' => 'cl',
        'Ekwador' => 'ec',
        'Meksyk' => 'mx',
        'USA' => 'us',
        'Kanada' => 'ca',
        'Jordania' => 'jo',
        'Antarktyda' => 'aq'
      }.freeze

      module_function

      # @param name [String] Polish catalog country name
      # @return [String, nil] uppercase ISO 3166-1 alpha-2 code, e.g. "PL"
      def code(name)
        (CODES[name] || CountryRecord.code_for(name))&.upcase
      end

      def supported?(name)
        !code(name).nil?
      end
    end
  end
end
