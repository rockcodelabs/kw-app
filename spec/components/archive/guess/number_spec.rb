# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Number do
  def guess(text)
    described_class.call(text)
  end

  describe 'after "nr" or "numer"' do
    it 'reads the number of an agreement' do
      expect(guess('UMOWA O DZIEŁO nr UM/12/2026')).to eq('UM/12/2026')
      expect(guess('UMOWA nr 12/2026')).to eq('12/2026')
      expect(guess('Umowa Nr: KW/3/2026')).to eq('KW/3/2026')
      expect(guess('Umowa numer 5/2026')).to eq('5/2026')
    end

    it 'copes with OCR gluing "nr" to the number' do
      expect(guess('UMOWA O DZIEŁO nrUM/12/2026')).to eq('UM/12/2026')
    end

    it 'leaves out the punctuation after the number' do
      expect(guess('zawarta w ramach umowy nr UM/12/2026, zwanej dalej')).to eq('UM/12/2026')
      expect(guess('Umowa nr 12/2026.')).to eq('12/2026')
    end

    it 'skips a number that is not a document number and goes on to the next' do
      expect(guess('Aneks nr 1 do umowy nr UM/12/2026')).to eq('UM/12/2026')
    end

    it 'does not take a house or class number, a phone number or a reference to a law' do
      expect(guess('Szkoła nr 12')).to be_nil
      expect(guess('nr telefonu 500-123-456')).to be_nil
      expect(guess('Dz. U. Nr 64 poz. 593 oraz nr 1907')).to be_nil
    end

    it 'takes a resolution number written with slashes, which has the shape of a date (number/month/year)' do
      expect(guess('Numer: 03/03/2025')).to eq('03/03/2025')
      expect(guess('Uchwała nr 3/2/2025')).to eq('3/2/2025')
    end

    it 'does not take a date with dots after "nr"' do
      expect(guess('nr 03.03.2025')).to be_nil
    end

    it 'does not take a date or a NIP' do
      expect(guess('nr 12.03.2026')).to be_nil
      expect(guess('nr 525-224-84-81')).to be_nil
      expect(guess('nr 5252248481')).to be_nil
    end
  end

  describe 'a case number (znak sprawy) written on a letter' do
    it 'reads the number after "Znak" or "Nasz znak"' do
      expect(guess('Nasz znak: BB-II.631.5.2026.KK')).to eq('BB-II.631.5.2026.KK')
      expect(guess('Znak sprawy RRGP.1510.3.2026.KS')).to eq('RRGP.1510.3.2026.KS')
    end

    it 'finds it at the start of the first lines, as offices print it' do
      expect(guess("Urząd Miasta Leszna\nBPiNW.1431.72.2026.PJ Leszno, dnia 29 kwietnia 2026 roku")).to eq('BPiNW.1431.72.2026.PJ')
      expect(guess("Podlaskie\nBB-II1.631.5.2026.KK Białystok, 22.01.2026 r.")).to eq('BB-II1.631.5.2026.KK')
      expect(guess("URZĄD GMINY\nKrzemieniewo, 30.04.2026 r.\nRRGP.1510.3.2026.KS")).to eq('RRGP.1510.3.2026.KS')
    end

    it 'does not look for it further down the letter' do
      filler = Array.new(20) { 'tekst' }.join("\n")

      expect(guess("#{filler}\nBPiNW.1431.72.2026.PJ")).to be_nil
    end

    it 'does not mistake a web address, an e-mail or a decimal for it' do
      expect(guess("www.krzemieniewo.pl\nugsekr@krzemieniewo.pl\n12.5.2026")).to be_nil
    end
  end

  describe 'which one wins' do
    it 'prefers a "znak" label over a "nr" label over a number at the top' do
      text = "BPiNW.1431.72.2026.PJ Leszno\nW sprawie umowy nr UM/12/2026\nZnak: ABC.5.2026"

      expect(guess(text)).to eq('ABC.5.2026')
      expect(guess("BPiNW.1431.72.2026.PJ Leszno\nW sprawie umowy nr UM/12/2026")).to eq('UM/12/2026')
      expect(guess('BPiNW.1431.72.2026.PJ Leszno')).to eq('BPiNW.1431.72.2026.PJ')
    end
  end

  it 'finds nothing in text without a number, blank text or nil' do
    expect(guess('Szanowny Panie, informuję')).to be_nil
    expect(guess('')).to be_nil
    expect(guess(nil)).to be_nil
  end
end
