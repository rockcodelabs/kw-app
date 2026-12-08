# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Counterparty do
  def guess(text, kind:)
    described_class.call(text, kind: kind)
  end

  describe 'a letter: the sender, from the letterhead' do
    it 'takes the first lines until the address' do
      text = "Urząd Miasta Leszna\nBPiNW.1431.72.2026.PJ Leszno, dnia 29 kwietnia 2026 roku\nSzanowny Panie"

      expect(guess(text, kind: 'letter')).to eq('Urząd Miasta Leszna')
    end

    it 'joins a letterhead that runs over several lines and puts capitals in order' do
      text = "URZĄD MARSZAŁKOWSKI\nWOJEWÓDZTWA PODLASKIEGO\n15-097 Białystok\nul. M. Curie-Skłodowskiej 14"

      expect(guess(text, kind: 'letter')).to eq('Urząd marszałkowski województwa podlaskiego')
    end

    it 'drops a one word logo above the name' do
      text = "Podlaskie\nURZĄD MARSZAŁKOWSKI\nWOJEWÓDZTWA PODLASKIEGO\n15-097 Białystok"

      expect(guess(text, kind: 'letter')).to eq('Urząd marszałkowski województwa podlaskiego')
    end

    it 'takes a letterhead of one line' do
      expect(guess("URZĄD GMINY KRZEMIENIEWO\n64-120 Krzemieniewo, ul. Dworcowa 34", kind: 'letter'))
        .to eq('Urząd gminy krzemieniewo')
    end

    it 'skips noise lines that OCR makes of a logo' do
      expect(guess("- |\nŚzchojjnj *\nUrząd Miasta Leszna\n64-120 Leszno", kind: 'letter')).to eq('Urząd Miasta Leszna')
    end

    it 'does not take a greeting, a place with a date, or an address for the sender' do
      expect(guess("Szanowny Panie,\nuprzejmie informuję", kind: 'letter')).to be_nil
      expect(guess("Kraków,\n12.03.2026\nSzanowny Panie", kind: 'letter')).to be_nil
      expect(guess("ul. Warszawska 5\n31-155 Kraków", kind: 'letter')).to be_nil
    end

    it 'does not take the club itself as the other side' do
      expect(guess("Klub Wysokogórski Kraków\nul. Warszawska 5, 31-155 Kraków", kind: 'letter')).to be_nil
    end

    it 'does not take a city only because it contains Kraków' do
      expect(guess("Urząd Miasta Krakowa\nPl. Wszystkich Świętych 3-4", kind: 'letter')).to eq('Urząd Miasta Krakowa')
    end

    it 'is not guessed when it is not known to be a letter: arbitrary first lines are not a name' do
      expect(guess("Urząd Miasta Leszna\n64-120 Leszno", kind: nil)).to be_nil
      expect(guess("Jakiś tekst\nbez żadnych danych", kind: nil)).to be_nil
    end
  end

  describe 'an agreement: the other party' do
    let(:text) do
      <<~TEXT
        UMOWA O DZIEŁO nr UM/12/2026
        zawarta pomiędzy Klubem Wysokogórskim Kraków, ul. Warszawska 5,
        31-155 Kraków, NIP 525-224-84-81, zwanym dalej Zamawiającym,
        a Panem Wojciechem Żółcińskim, zamieszkałym w Zakopanem,
        ul. Józefa Piłsudskiego 12, zwanym dalej Wykonawcą.
      TEXT
    end

    it 'takes the party after "a", without "Pan"' do
      expect(guess(text, kind: 'agreement')).to eq('Wojciechem Żółcińskim')
    end

    it 'takes an institution up to its seat' do
      text = "zawarta pomiędzy Klubem Wysokogórskim Kraków, zwanym dalej Zamawiającym,\na Fundacją Cyber-Complex z siedzibą w Piątnicy, zwaną dalej Wykonawcą"

      expect(guess(text, kind: 'agreement')).to eq('Fundacją Cyber-Complex')
    end

    it 'takes the other party also when the club is named second' do
      text = "zawarta pomiędzy Panem Janem Kowalskim, zwanym dalej Wykonawcą,\na Klubem Wysokogórskim Kraków, zwanym dalej Zamawiającym"

      expect(guess(text, kind: 'agreement')).to eq('Janem Kowalskim')
    end

    it 'takes the first party when the club is not named at all' do
      text = "zawarta pomiędzy Fundacją Alfa, zwaną dalej Zleceniodawcą,\na Panią Anną Nowak, zwaną dalej Zleceniobiorcą"

      expect(guess(text, kind: 'agreement')).to eq('Fundacją Alfa')
    end

    it 'does not use the letterhead rule for an agreement' do
      expect(guess("UMOWA O DZIEŁO\nnr UM/12/2026\nzawarta w Krakowie", kind: 'agreement')).to be_nil
    end

    it 'finds nobody in text that names no parties' do
      expect(guess('UMOWA O DZIEŁO zawarta w Krakowie', kind: 'agreement')).to be_nil
    end
  end

  it 'copes with blank text and nil' do
    expect(guess('', kind: 'letter')).to be_nil
    expect(guess(nil, kind: 'agreement')).to be_nil
  end
end
