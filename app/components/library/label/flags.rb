# frozen_string_literal: true

require 'pathname'

module Library
  module Label
    # Maps the Polish country names of Library::Catalog::COUNTRIES to ISO 3166-1 alpha-2 codes and to the
    # pre-rendered 128x96 1-bit flag PNGs stored in flags/ (see flags/README.md for how they were made).
    module Flags
      ASSET_DIR = Pathname.new(__dir__).join('flags').freeze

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
        'Albania' => 'al',
        'Bułgaria' => 'bg',
        'Rumunia' => 'ro',
        'Ukraina' => 'ua',
        'Grecja' => 'gr',
        'Turcja' => 'tr',
        'Gruzja' => 'ge',
        'Norwegia' => 'no',
        'Szwecja' => 'se',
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
        CODES[name]&.upcase
      end

      # @param name [String] Polish catalog country name
      # @return [Pathname, nil] committed 128x96 1-bit PNG of the flag
      def asset_path(name)
        iso = CODES[name]
        iso && ASSET_DIR.join("#{iso}.png")
      end

      def supported?(name)
        CODES.key?(name)
      end
    end
  end
end
