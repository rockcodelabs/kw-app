# frozen_string_literal: true

module Library
  # Keyword rules that read a book title (Polish, English, German, French, Czech, Slovak...) and guess what the
  # catalog fields would be. Conservative on purpose: a rule must be clearly about the thing, no rule means no
  # guess. Used by Library::Operation::BackfillCatalog, which only fills blanks. The text is matched without
  # accents and in lower case.
  module TitleGuess
    # [pattern, countries]. All matching rules add their countries.
    COUNTRY_RULES = [
      [/tatry polskie|polskich tatrach|tatr polskich|polskie tatry|czerwone wierchy|kasprowy|giewont|zakopane|podhale|morskim oku|turystyczne jaskinie tatr|skitouring w tatrach polskich|jaskinie (tatrzanskiego|tpn)|\btpn\b/, %w[Polska]],
      [/\bjura\b(?!.*(schweiz|szwajc))|skalki|jaskinie (wyzyny|polskich|pienin)|gora zborow|dolina (bedkowska|kobylanska)|podzamcze|koloczek|zamarla turnia|kazalnica|\bztm\b|brama krakowska|korona polnocnego krakowa|rudawy|sudety|ziemia klodzka|beskid|gorce|pieniny|podkarpacie|szczeliniec|masyw sniezn|hejszowina|polskie gory|wielka korona tatr|koscielec|zadni mnich|zabi mnich|kopa spadowa|mieguszowieckie i cubryna|czolowka miegusza|nizn?ie rysy|nieznane tatry|drogi zimowo-klasyczne|najpiekniejsze (szczyty tatrzanskie|letnie drogi)|najciekawsze wspinaczki skalne tatr|50 tatrzanskich|200 drog wspinaczkowych w tatrach|przewodnik przyrodniczy po tatrach|122 drogi|standardy wspinaczkowe w morskim/, %w[Polska]],
      [/\btatry\b|\btatr\b|tatrach|tatrzansk|przewodnik taternicki|taternicki|wysokie tatry/, %w[Polska Słowacja]],
      [/polsko-czeskiego|polsko-czesk/, %w[Polska Czechy]],
      [/spisz|oraw|high tatras|\btatras\b/, %w[Polska Słowacja]],
      [/gory sokole/, %w[Polska]],
      [/vysok|tatransk|belansk|nizke tatry|sulov|banska bystrica|trencin|karpaty - rock|male karpaty|skalky vychodneho|demanowska|slowack|slovensk|slovakia|slovak/, %w[Słowacja]],
      [/adrspa|broumov|krizov|ostas|teplice|cesk(y|i|a) |český|czesk|moravsk|pruvodce/, %w[Czechy]],
      [/elbtal|labske udoli/, %w[Niemcy Czechy]],
      [/franken|elbsandsten|ostalb|\balb\b|blautal|munchen|allgau|berchtesgaden|\bschwab/, %w[Niemcy]],
      [/osterreich|austria|hochschwab|tirol|salzburg|rax und|hollental|keltenkalk|glockner|venediger|alp(y|en) austriack|ferraty alp austriackich/, %w[Austria]],
      [/schweiz|szwajc|swiss|berner alpen|romande|suisse/, %w[Szwajcaria]],
      [/france|francuski|francja|francaises|franzosische|oisans|chamonix|mont.?blanc|corse|corsica|cote d.azur|buoux|pennavaire|dauphine|savoyen|vallee blanche|aiguille|escalades a bavedda|haute.route|\bfalaises\b/, %w[Francja]],
      [/dolomit|\barco\b|sarca|masino|bregaglia|disgrazia|val di mello|valle dell.orco|\bfinale\b|ligure|sardini|sardegna|sicil|lario|arrampica|trento|valsugana|aosta|torinesi|tuscany|\belba\b|monviso|cortina|supramonte|pietra di luna|multipitch nelle|roccia di sole|brenta|garda|italia|trentino/, %w[Włochy]],
      [/espana|spain|hiszpan|costa blanca|chorro|tenerife|teneryf|catalunya|catalan|lleida|chulilla|pirineo|llierca|esquis pirineo|rutas con esquis/, %w[Hiszpania]],
      [/andorra/, %w[Andora]],
      [/portugal/, %w[Portugalia]],
      [/slovenij|slovenia|slowenia|slowensk|slovenski|drevenik|kalamarka|zimski vzponi|kraski rob|veliraztezajne|vecraztezajne|sportnoplezalni|slovenija/, %w[Słowenia]],
      [/croatia|chorwac|paklenica|istria/, %w[Chorwacja]],
      [/serbia|srbij/, %w[Serbia]],
      [/bosnia/, %w[Bośnia\ i\ Hercegowina]],
      [/montenegro|czarnogor/, %w[Czarnogóra]],
      [/greece|grecja|meteora|kalymnos|leonidio|kyparissi|\bcrete\b|\bkreta\b|\bevia\b|manikia|karpathos/, %w[Grecja]],
      [/antalya|turkey|turcja/, %w[Turcja]],
      [/\bmalta\b/, %w[Malta]],
      [/norway|norwegia|lofoten|setesdal/, %w[Norwegia]],
      [/morocco|maroko|todra|todgha|anti-atlas|taghia/, %w[Maroko]],
      [/\bnepal|himalaje nepalu/, %w[Nepal]],
      [/pakistan|karakoram|baltoro|hispar|haramosh|spantik|rakaposhi/, %w[Pakistan]],
      [/\bchina\b|chiny|yangshuo|shisha pangma 8027/, %w[Chiny]],
      [/\bperu\b/, %w[Peru]],
      [/patagonia|chalten/, %w[Argentyna]],
      [/yosemite|tuolumne|parki narodowe usa|california|\busa\b/, %w[USA]],
      [/svaneti/, %w[Gruzja]],
      [/kyrgyz|kirgi/, %w[Kirgistan]],
      [/kazakh|kazach/, %w[Kazachstan]]
    ].freeze

    DISCIPLINE_RULES = [
      [/wspinacz|climb|kletter|escalad|arrampic|\btopo\b|bouldertopo|crags?\b|falais|falesie|multipitch|plaisir|sportnoplez|horolez|taternick|rock\b|\bwalls\b|bigwall|sportklettern|\brocks?\b/, 'wspinaczkowy'],
      [/skitour|ski touring|skiing|narciarstw|esquis|skialp|lyzov|ski de randonnee|na nartach|nartach/, 'skiturowy'],
      [/trekking|turystyczn|turisticky|tourist|wedrowk|wybor tras turyst/, 'trekkingowy'],
      [/\blod\b|\blodu\b|lodow|\bice\b|glace|\beis\b|firn|cascades|zimow|winter|zimski|snow, ice|mikst|dry-?tooling/, 'lodowy'],
      [/jaskini|\bcaves?\b|barlang/, 'jaskiniowy'],
      [/ferrat/, 'ferraty'],
      [/boulder/, 'bouldering'],
      [/hochtour|hochgebirg|haute.route|czterotysiecz|trzytysiecz|alpinism|alpine climbing/, 'alpinistyczny']
    ].freeze

    GUIDE_WORDS = /przewodnik|climbing guide|guidebook|rock climbing|kletterf|fuhrer|sprievodca|pruvodce|vodnik|guide to|guide des|map and guide|schweiz (extrem|plaisir)|jaskinie (tatrzanskiego|polskich|wyzyny|pienin|tpn)|mikst/
    NOT_GUIDE_WORDS = /technique|teach yourself|crack climbing|poradnik|wywiad|opowiesc/
    MAGAZINE_WORDS = /\Arevista |\Aczasopismo|\Amagazyn /

    module_function

    # @return [String] lower case, without accents ("Mięguszowiecki" => "mieguszowiecki")
    def normalize(text)
      ActiveSupport::Inflector.transliterate(text.to_s.downcase).squish
    end

    # @return [Array<String>] catalog country names (in COUNTRIES order, no duplicates), [] when nothing matches
    def countries(title)
      text = normalize(title)
      names = COUNTRY_RULES.select { |pattern, _| text.match?(pattern) }.flat_map(&:last).uniq
      names = %w[Polska] if names.include?('Polska') && names.include?('Słowacja') && polish_only?(text)
      names = names - %w[Słowacja Polska] + %w[Słowacja] if names.include?('Słowacja') && sk_only?(text)
      names.sort_by { |name| Catalog::COUNTRIES.index(name) || Catalog::COUNTRIES.size }
    end

    # @return [Array<String>] catalog discipline names
    def disciplines(title)
      text = normalize(title)
      found = DISCIPLINE_RULES.select { |pattern, _| text.match?(pattern) }.map(&:last).uniq
      # "przewodnik wspinaczkowy po skałach i jaskiniach" is a climbing guide, not a caving one.
      found -= %w[jaskiniowy] if text.match?(/wspinacz|skalk/)
      found
    end

    # @return [String, nil] 'guide' or 'magazine' when the title says so, nil otherwise
    def doc_type(title)
      text = normalize(title)
      return 'magazine' if text.match?(MAGAZINE_WORDS)
      return 'guide' if text.match?(GUIDE_WORDS) && !text.match?(NOT_GUIDE_WORDS)

      nil
    end

    # @return [Integer, nil] a plausible publication year found in text such as "Kraków 2017"
    def year(text)
      found = text.to_s.scan(/(?<!\d)(1[89]\d\d|20\d\d)(?!\d)/).flatten.map(&:to_i).select { |value| value <= Date.current.year }
      found.last
    end

    def polish_only?(text)
      text.match?(/polskie tatry|tatry polskie|polskich tatrach|tatrach polskich|tatr polskich|czerwone wierchy|kasprowy|giewont|zakopane|podhale|tatrzanskiego parku|\btpn\b|turystyczne jaskinie tatr/)
    end

    def sk_only?(text)
      text.match?(/vysok|tatransk|belansk|nizke tatry|slowack|slovensk/) && !text.match?(/polsk|przewodnik taternicki|morskim oku/)
    end
  end
end
