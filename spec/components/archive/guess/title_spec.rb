# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Title do
  def guess(text, kind:)
    described_class.call(text, kind: kind)
  end

  describe 'an agreement' do
    it 'takes the heading without its number, in normal capitals' do
      expect(guess("Kraków, 12.03.2026\nUMOWA O DZIEŁO nr UM/12/2026\nzawarta pomiędzy", kind: 'agreement'))
        .to eq('Umowa o dzieło')
    end

    it 'keeps a heading that is already in normal case' do
      expect(guess("Umowa wolontariatu\nzawarta w dniu", kind: 'agreement')).to eq('Umowa wolontariatu')
    end

    it 'keeps the number of an annex but not the number of the agreement it belongs to' do
      expect(guess("ANEKS nr 1 do umowy o dzieło nr UM/12/2026\n§ 1", kind: 'agreement'))
        .to eq('Aneks nr 1 do umowy o dzieło')
    end

    it 'takes an arrangement' do
      expect(guess("POROZUMIENIE\nzawarte w dniu 12.03.2026", kind: 'agreement')).to eq('Porozumienie')
    end

    it 'has no title when there is no heading in the first lines' do
      filler = Array.new(20) { 'tekst' }.join("\n")

      expect(guess("#{filler}\nUMOWA", kind: 'agreement')).to be_nil
    end
  end

  describe 'a letter' do
    it 'takes the subject after "Dotyczy:"' do
      expect(guess("Urząd\nDotyczy: dofinansowania obozu wspinaczkowego\nSzanowny Panie", kind: 'letter'))
        .to eq('Dofinansowania obozu wspinaczkowego')
    end

    it 'takes the part after "w sprawie", also across lines' do
      text = "W odpowiedzi na pismo z dn. 01.01.2026 r. w sprawie możliwości uzyskania\ndofinansowania obozu informuję, że"

      expect(guess(text, kind: 'letter')).to eq('Pismo w sprawie możliwości uzyskania dofinansowania obozu')
    end

    it 'cuts a very long subject at a word, within 120 characters' do
      text = "W odpowiedzi w sprawie #{'długiego przedmiotu pisma ' * 12}informuję"

      title = guess(text, kind: 'letter')

      expect(title.length).to be <= 120
      expect(title).to start_with('Pismo w sprawie długiego przedmiotu')
      expect(title).not_to end_with(' ')
      expect(title).to match(/pisma\z|przedmiotu\z|długiego\z/)
    end

    it 'has no title when the letter names no subject' do
      expect(guess("Szanowny Panie,\nuprzejmie informuję", kind: 'letter')).to be_nil
    end
  end

  it 'has no title when the kind is not known' do
    expect(guess('UMOWA O DZIEŁO', kind: nil)).to be_nil
  end

  it 'copes with blank text and nil' do
    expect(guess('', kind: 'agreement')).to be_nil
    expect(guess(nil, kind: 'letter')).to be_nil
  end
end
