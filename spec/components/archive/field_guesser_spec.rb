# frozen_string_literal: true

require 'rails_helper'

# Whole documents, as OCR reads them. The letters follow the layout of real office letters (letterhead, case number,
# place and date, subject); all names and numbers here are made up or public institutions.
RSpec.describe Archive::FieldGuesser do
  subject(:guesser) { described_class.new }

  let(:resolution) do
    <<~TEXT
      Uchwała Zarządu Klubu Wysokogórskiego Kraków

      Numer: 03/03/2025

      Data przyjęcia uchwały: 04.03.2025 r.

      Tytuł: Zwołanie Wyborczego Walnego Zebrania Członków Klubu Wysokogórskiego Kraków na dzień 14 maja 2025 roku.

      Zebranie odbędzie się w Krakowie, w dniu 14 maja 2025 r. o godzinie 17.30.
    TEXT
  end

  let(:contract) do
    <<~TEXT
      Kraków, 12.03.2026 r.

      UMOWA O DZIEŁO nr UM/12/2026

      zawarta pomiędzy Klubem Wysokogórskim Kraków, ul. Warszawska 5,
      31-155 Kraków, NIP 525-224-84-81, zwanym dalej Zamawiającym,
      a Panem Wojciechem Żółcińskim, zamieszkałym w Zakopanem,
      ul. Józefa Piłsudskiego 12, zwanym dalej Wykonawcą.

      § 1. Przedmiot umowy
      Wykonawca zobowiązuje się do przeprowadzenia szkolenia z zakresu
      wspinaczki skalnej w dniach 4-6 kwietnia 2026 r., a Zamawiający do
      zapłaty wynagrodzenia.

      § 2. Wynagrodzenie
      Za wykonanie dzieła Wykonawca otrzyma kwotę 2 400,00 zł brutto,
      płatną przelewem w terminie 14 dni od dnia przyjęcia dzieła.

      Zamawiający:                              Wykonawca:
      Anna Nowak, Prezes Zarządu                Wojciech Żółciński
    TEXT
  end

  let(:letter_with_subject_missing) do
    <<~TEXT
      Urząd Miasta Leszna
      BPiNW.1431.72.2026.PJ Leszno, dnia 29 kwietnia 2026 roku

      Szanowny Panie,
      w odpowiedzi na wniosek o udostępnienie informacji publicznej, złożony na podstawie
      art. 2 ust. 1 oraz art. 10 ust. 1 ustawy z dnia 6 września 2001 r. o dostępie do informacji
      publicznej, uprzejmie informuję, iż wsparcie udzielone przez Miasto Leszno Unii Leszno
      w latach 2019-2026 przedstawiało się następująco:
      Z poważaniem
    TEXT
  end

  let(:letter_with_subject) do
    <<~TEXT
      Podlaskie
      URZĄD MARSZAŁKOWSKI
      WOJEWÓDZTWA PODLASKIEGO
      15-097 Białystok
      ul. M. Curie-Skłodowskiej 14
      BB-II1.631.5.2026.KK Białystok, 22.01.2026 r.
      Fundacja Cyber-Complex
      Górki Sypniewo 1
      18-421 Piątnica
      W odpowiedzi na pismo z dn. 01.01.2026 r. w sprawie możliwości uzyskania
      dofinansowania na realizację inwestycji związanych z budową lub adaptacją budowli
      ochronnych w ramach Programu OLiOC informuję, że Samorząd Województwa Podlaskiego,
      nie dofinansowuje osób fizycznych i organizacji pozarządowych w przedmiotowym zakresie.
      Ponadto art. 17 i art. 19 ustawy z dnia 05 grudnia 2024 r. o ochronie ludności (Dz. U. 2024 poz. 1907)
      z up. MARSZAŁKA WOJEWÓDZTWA
    TEXT
  end

  let(:short_letter) do
    <<~TEXT
      URZĄD GMINY KRZEMIENIEWO
      64-120 Krzemieniewo, ul. Dworcowa 34, powiat leszczyński
      Tel.: (0-65) 536-92-00,
      e-mail: ugsekr@krzemieniewo.pl www.krzemieniewo.pl
      Krzemieniewo, 30.04.2026 r.
      RRGP.1510.3.2026.KS
      Szanowny Panie,
      odpowiadając na Pana wniosek dotyczący umieszczenia w Biuletynie Informacji
      Publicznej informuję, że wniosek został umieszczony na BIP.
      Z poważaniem
    TEXT
  end

  it 'reads an agreement: kind, title, date, number, the other party and the NIP' do
    guess = guesser.call(contract)

    expect(guess.fields).to eq(
      kind: 'agreement', title: 'Umowa o dzieło', document_date: Date.new(2026, 3, 12),
      external_number: 'UM/12/2026', counterparty_name: 'Wojciechem Żółcińskim'
    )
    expect(guess.nips).to eq(%w[5252248481])
  end

  it 'reads a letter without a subject: sender, case number, date, and a title that names the sender' do
    guess = guesser.call(letter_with_subject_missing)

    expect(guess.fields).to eq(
      kind: 'letter', title: 'Pismo - Urząd Miasta Leszna', document_date: Date.new(2026, 4, 29),
      external_number: 'BPiNW.1431.72.2026.PJ', counterparty_name: 'Urząd Miasta Leszna'
    )
    expect(guess.nips).to be_empty
  end

  it 'reads a letter with a subject, taking the date of the letter and not of the one it answers' do
    guess = guesser.call(letter_with_subject)

    expect(guess.fields).to include(
      kind: 'letter', document_date: Date.new(2026, 1, 22), external_number: 'BB-II1.631.5.2026.KK',
      counterparty_name: 'Urząd marszałkowski województwa podlaskiego'
    )
    expect(guess.fields[:title]).to start_with('Pismo w sprawie możliwości uzyskania dofinansowania')
    expect(guess.fields[:title].length).to be <= 120
  end

  it 'reads a short letter' do
    expect(guesser.call(short_letter).fields).to include(
      kind: 'letter', document_date: Date.new(2026, 4, 30), external_number: 'RRGP.1510.3.2026.KS',
      counterparty_name: 'Urząd gminy krzemieniewo', title: 'Pismo - Urząd gminy krzemieniewo'
    )
  end

  it 'reads a board resolution: the number is not taken for a date, the adoption date is' do
    result = guesser.call(resolution)

    expect(result.fields).to include(external_number: '03/03/2025', document_date: Date.new(2025, 3, 4))
  end

  it 'does not guess the author' do
    expect(guesser.call(contract).fields).not_to have_key(:author)
  end

  it 'returns only what it found, never a made up value' do
    guess = guesser.call("Jakiś tekst\nbez żadnych danych")

    expect(guess.fields).to eq({})
    expect(guess.nips).to eq([])
  end

  it 'copes with OCR damage: a broken case number is left out, the rest is kept' do
    damaged = letter_with_subject.sub('BB-II1.631.5.2026.KK', 'BB-|l.631.5.2026.KK').sub('URZĄD', 'URZAD')

    guess = guesser.call(damaged)

    expect(guess.fields).not_to have_key(:external_number)
    expect(guess.fields).to include(kind: 'letter', document_date: Date.new(2026, 1, 22))
    expect(guess.fields[:counterparty_name]).to match(/marszałkowski województwa podlaskiego/i)
  end

  it 'copes with a garbled page: no crash, nothing invented' do
    garbage = "'OR]NIQ łZ 00'007 Z S30MĄ ELAZJĄO\n@@## !!\n\u0000\u0007\n" * 5

    expect { guesser.call(garbage) }.not_to raise_error
    expect(guesser.call(garbage).fields).not_to have_key(:kind)
  end

  it 'copes with blank text and nil' do
    expect(guesser.call('').fields).to eq({})
    expect(guesser.call(nil).fields).to eq({})
    expect(guesser.call("  \n\n ").nips).to eq([])
  end

  it 'only reads the start of a very long text, so a huge page cannot slow it down' do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    guesser.call("#{contract}\n#{'tekst ' * 500_000}")

    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 2
  end

  it 'gives the same answer twice' do
    expect(guesser.call(contract)).to eq(guesser.call(contract))
  end
end
