# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::TitleGuess do
  describe '.countries' do
    {
      'Vysoke Tatry horolezecky srievodca Diel II' => %w[Słowacja],
      'Tatry Wysokie przewodnik taternicki, część I' => %w[Polska Słowacja],
      'Tatry Polskie : przewodnik po środkowej części' => %w[Polska],
      'Tatry przewodnik szczegółowy, tom 3 Czerwone Wierchy' => %w[Polska],
      'Jura Południowa. Przewodnik wspinaczkowy' => %w[Polska],
      'Skałki Rzędkowickie : przewodnik wspinaczkowy' => %w[Polska],
      'Extrem Jura - Schweiz (Szwajcaria)' => %w[Szwajcaria],
      'Kletterfuhrer Elbtal - Climbing guide Labske Udoli' => %w[Czechy Niemcy],
      'Franken 1 - Nordlicher Frankenjura' => %w[Niemcy],
      'Dolomiten Vertikal, Band Süd' => %w[Włochy],
      'Arrampicate in Dolomiti' => %w[Włochy],
      'Escalada en Tenerife' => %w[Hiszpania],
      'Costa Blanca climbs' => %w[Hiszpania],
      'Kalymnos Rock Climbing Guidebook' => %w[Grecja],
      'Mont Blanc Massif Envers des Aiguilles' => %w[Francja],
      'Lofoten Climbs' => %w[Norwegia],
      'Paklenica Climbing Guide' => %w[Chorwacja],
      'Yosemite Bigwalls. The Complete Guide' => %w[USA],
      'Kalamarka - skały po słoweńsku IV' => %w[Słowenia],
      'Hochschwab Przewodnik wspinaczkowy' => %w[Austria],
      'Nepal : przewodnik trekkingowy' => %w[Nepal],
      'Morocco Rock The Anti-Atlas' => %w[Maroko],
      'Sicily' => %w[Włochy],
      'Cho Oyu Himal' => [],
      'Pamir' => [],
      'Andy' => []
    }.each do |title, expected|
      it "reads #{title.inspect} as #{expected.inspect}" do
        expect(described_class.countries(title)).to eq(expected)
      end
    end

    it 'only returns names of the catalog' do
      titles = ['Tatry', 'Dolomity', 'Bosnia and Herzegovina rock climbing guide', 'Si Escalada Sportiva', 'Serbia']

      expect(titles.flat_map { |title| described_class.countries(title) } - Library::Catalog::COUNTRIES).to be_empty
    end
  end

  describe '.disciplines' do
    it 'guesses the guide types from the title' do
      expect(described_class.disciplines('Tatry Wysokie przewodnik taternicki')).to eq(%w[wspinaczkowy])
      expect(described_class.disciplines('Skitouring w Tatrach Polskich')).to eq(%w[skiturowy])
      expect(described_class.disciplines('Jaskinie Pienin')).to eq(%w[jaskiniowy])
      expect(described_class.disciplines('Góra Zborów : przewodnik wspinaczkowy po skałach i jaskiniach')).to eq(%w[wspinaczkowy])
      expect(described_class.disciplines('Ferraty Alp Austriackich (Tom 1)')).to eq(%w[ferraty])
      expect(described_class.disciplines('Allgau - Block Boulder Topo')).to include('bouldering')
      expect(described_class.disciplines('Alpejskie czterotysięczniki')).to eq(%w[alpinistyczny])
    end

    it 'only returns names of the catalog' do
      guessed = described_class.disciplines('Winter climbs and ski touring, caves, ferrata, boulder, trekking')

      expect(guessed - Library::Catalog::DISCIPLINES).to be_empty
    end

    it 'guesses nothing from an unclear title' do
      expect(described_class.disciplines('Etos bezmyślności')).to eq([])
    end
  end

  describe '.doc_type' do
    it 'recognises a guide by its words' do
      expect(described_class.doc_type('Kraški Rob/Karst Edge - Climbing Guide')).to eq('guide')
      expect(described_class.doc_type('Skałki podczęstochowskie : przewodnik wspinaczkowy')).to eq('guide')
      expect(described_class.doc_type('Schweiz extrem - West - Band I')).to eq('guide')
      expect(described_class.doc_type('Jaskinie Tatrzańskiego Parku Narodowego Tom 2')).to eq('guide')
    end

    it 'recognises a periodical' do
      expect(described_class.doc_type('Revista Peruana de Andinismo y Glaciologia 1971')).to eq('magazine')
    end

    it 'leaves technique books and stories alone' do
      expect(described_class.doc_type('Mountain Climbing The Teach Yourself Books')).to be_nil
      expect(described_class.doc_type('Alpine Climbing Techniques to Take You Higher')).to be_nil
      expect(described_class.doc_type('Kukuczka. Opowieść o najsłynniejszym himalaiście')).to be_nil
      expect(described_class.doc_type('Korona Ziemi Nie-Poradnik zdobywcy')).to be_nil
    end
  end

  describe '.year' do
    it 'finds the last plausible year' do
      expect(described_class.year('Corsier Sur Vavey 2003')).to eq(2003)
      expect(described_class.year('1964')).to eq(1964)
      expect(described_class.year('Warszawa : Wyd. Gebethner, 1923, wyd. 2 z 1999')).to eq(1999)
    end

    it 'ignores text without a year, odd numbers and the future' do
      expect(described_class.year('[brak daty wyd.]')).to be_nil
      expect(described_class.year('!955')).to be_nil
      expect(described_class.year('nr 12345')).to be_nil
      expect(described_class.year("Kraków #{Date.current.year + 3}")).to be_nil
      expect(described_class.year(nil)).to be_nil
    end
  end
end
