# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Kind do
  def guess(text)
    described_class.call(text)
  end

  let(:agreement) do
    <<~TEXT
      Kraków, 12.03.2026 r.
      UMOWA O DZIEŁO nr UM/12/2026
      zawarta pomiędzy Klubem Wysokogórskim Kraków a Panem Janem Kowalskim, zwanym dalej Wykonawcą.
      § 1. Przedmiot umowy
      § 2. Wynagrodzenie
    TEXT
  end

  let(:letter) do
    <<~TEXT
      Urząd Miasta Leszna
      Leszno, dnia 29 kwietnia 2026 roku
      Szanowny Panie,
      w odpowiedzi na Pana wniosek uprzejmie informuję, że umowa została podpisana.
      Z poważaniem
    TEXT
  end

  it 'recognises an agreement' do
    expect(guess(agreement)).to eq('agreement')
  end

  it 'recognises an annex and an arrangement as agreements' do
    expect(guess("ANEKS nr 1\ndo umowy nr UM/12/2026\n§ 1\n§ 2")).to eq('agreement')
    expect(guess("POROZUMIENIE\nzawarte w dniu 12.03.2026 pomiędzy stronami")).to eq('agreement')
  end

  it 'recognises a letter' do
    expect(guess(letter)).to eq('letter')
  end

  it 'does not take a letter for an agreement because it talks about one' do
    expect(guess(letter)).to eq('letter')
    expect(guess("Szanowny Panie,\nw sprawie umowy z dnia 12.03.2026 uprzejmie informuję\nZ poważaniem")).to eq('letter')
  end

  it 'recognises an answer without a greeting' do
    expect(guess("Urząd Marszałkowski\nW odpowiedzi na pismo z dn. 01.01.2026 r. informuję, że nie dofinansowujemy")).to eq('letter')
  end

  it 'only trusts the heading of an agreement near the top' do
    filler = Array.new(30) { 'zwykły tekst' }.join("\n")

    expect(guess("#{filler}\nUMOWA O DZIEŁO")).to be_nil
  end

  it 'says nothing when it cannot tell' do
    expect(guess('Jakiś tekst bez wskazówek')).to be_nil
    expect(guess('')).to be_nil
    expect(guess(nil)).to be_nil
  end

  it 'says nothing when the signs point both ways equally' do
    expect(guess("UMOWA\nSzanowny Panie,\nuprzejmie informuję")).to be_nil
  end
end
