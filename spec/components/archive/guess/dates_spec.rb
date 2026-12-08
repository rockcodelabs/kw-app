# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Dates do
  def guess(text)
    described_class.call(text)
  end

  describe 'numeric dates' do
    it 'reads day.month.year' do
      expect(guess('Kraków, 12.03.2026 r.')).to eq(Date.new(2026, 3, 12))
    end

    it 'reads other separators and one digit days and months' do
      expect(guess('Kraków, 12/03/2026')).to eq(Date.new(2026, 3, 12))
      expect(guess('Kraków, 12-03-2026')).to eq(Date.new(2026, 3, 12))
      expect(guess('Kraków, 2.3.2026 r.')).to eq(Date.new(2026, 3, 2))
    end

    it 'copes with the spaces OCR puts around the dots' do
      expect(guess('Kraków, 12 . 03 . 2026 r.')).to eq(Date.new(2026, 3, 12))
    end
  end

  describe 'written dates' do
    it 'reads "29 kwietnia 2026 roku"' do
      expect(guess('Leszno, dnia 29 kwietnia 2026 roku')).to eq(Date.new(2026, 4, 29))
    end

    it 'knows all twelve months in the form used in dates' do
      names = %w[stycznia lutego marca kwietnia maja czerwca lipca sierpnia września października listopada grudnia]

      dates = names.map { |name| guess("Kraków, 10 #{name} 2026 r.") }

      expect(dates).to eq((1..12).map { |month| Date.new(2026, month, 10) })
    end

    it 'does not mind capitals, extra spaces or missing diacritics' do
      expect(guess('KRAKÓW, 5 WRZEŚNIA 2026')).to eq(Date.new(2026, 9, 5))
      expect(guess('Krakow, 5 pazdziernika   2026 r.')).to eq(Date.new(2026, 10, 5))
      expect(guess('Krakow, 5 wrzesnia 2026 r.')).to eq(Date.new(2026, 9, 5))
    end

    it 'ignores a word that is not a month' do
      expect(guess('Kraków, 12 osób 2026')).to be_nil
    end
  end

  describe 'which date is the date of the document' do
    it 'prefers the date next to the place at the top over a date mentioned later' do
      text = <<~TEXT
        BB-II1.631.5.2026.KK Białystok, 22.01.2026 r.
        W odpowiedzi na pismo z dn. 01.01.2026 r. w sprawie dofinansowania informuję
      TEXT

      expect(guess(text)).to eq(Date.new(2026, 1, 22))
    end

    it 'does not take the date of a letter that is answered, even when it comes first' do
      text = "W odpowiedzi na pismo z dnia 01.01.2026 r. informuję\nKraków, 22.01.2026 r."

      expect(guess(text)).to eq(Date.new(2026, 1, 22))
    end

    it 'does not take a deadline or the date of a law' do
      text = <<~TEXT
        Kraków, 12.03.2026 r.
        Zgodnie z ustawą z dnia 6 września 2001 r. o dostępie do informacji publicznej
        Prosimy o odpowiedź do dnia 15.12.2026 r.
      TEXT

      expect(guess(text)).to eq(Date.new(2026, 3, 12))
    end

    it 'takes the first date when nothing marks the right one' do
      expect(guess("Umowa\n12.03.2026\n15.04.2026")).to eq(Date.new(2026, 3, 12))
    end

    it 'does not read a case number as a date' do
      expect(guess('BB-II1.631.5.2026.KK Białystok, 22.01.2026 r.')).to eq(Date.new(2026, 1, 22))
      expect(guess('RRGP.1510.3.2026.KS')).to be_nil
      expect(guess('nr 1431.72.2026')).to be_nil
    end

    it 'takes a date far down the page only when it stands in a dated place' do
      filler = Array.new(60) { 'tekst bez daty' }.join("\n")

      expect(guess("#{filler}\n12.03.2026")).to be_nil
      expect(guess("#{filler}\nKraków, 12.03.2026")).to eq(Date.new(2026, 3, 12))
    end
  end

  describe 'dates that cannot be right' do
    it 'ignores a date that does not exist' do
      expect(guess('Kraków, 31.02.2026')).to be_nil
      expect(guess('Kraków, 12.13.2026')).to be_nil
    end

    it 'ignores a year before 1900 or more than a year ahead (an OCR slip)' do
      expect(guess('Kraków, 12.03.1899')).to be_nil
      expect(guess("Kraków, 12.03.#{Date.current.year + 3}")).to be_nil
    end

    it 'goes on to the next date when the first one is impossible' do
      expect(guess("Kraków, 31.02.2026\n12.03.2026")).to eq(Date.new(2026, 3, 12))
    end
  end

  describe 'a document number that looks like a date' do
    it 'is not a date: "Numer: 03/03/2025" on a resolution' do
      expect(guess('Numer: 03/08/2025')).to be_nil
      expect(guess('Nr 03/03/2025')).to be_nil
      expect(guess('uchwała nr: 12.03.2026')).to be_nil
    end

    it 'does not hide the real date next to it' do
      text = "Numer: 03/03/2025\nData przyjęcia uchwały: 04.03.2025 r.\nZebranie odbędzie się 14 maja 2025 r."

      expect(guess(text)).to eq(Date.new(2025, 3, 4))
    end

    it 'still reads a date after other words that end in "nr"' do
      expect(guess('Kraków, dnia 12.03.2026')).to eq(Date.new(2026, 3, 12))
    end
  end

  it 'finds nothing in text without a date, blank text or nil' do
    expect(guess('Umowa bez daty')).to be_nil
    expect(guess('')).to be_nil
    expect(guess(nil)).to be_nil
  end
end
