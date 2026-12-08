# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::NameMatcher do
  describe '.tokens' do
    it 'lowercases, removes diacritics and splits on anything that is not a letter or digit' do
      expect(described_class.tokens('Wojciech Żółciński')).to eq(%w[wojciech zolcinski])
      expect(described_class.tokens('Cyber-Complex, Sp.')).to eq(%w[cyber complex])
      expect(described_class.tokens('ŁÓDŹ')).to eq(%w[lodz])
    end

    it 'drops generic words and very short words, so only the distinguishing words are left' do
      expect(described_class.tokens('Urząd Miasta Leszna')).to eq(%w[leszna])
      expect(described_class.tokens('Fundacja Cyber-Complex Sp. z o.o.')).to eq(%w[cyber complex])
      expect(described_class.tokens('Pan Jan Kowalski')).to eq(%w[jan kowalski])
    end

    it 'keeps numbers (street numbers, years) as words' do
      expect(described_class.tokens('Szkoła nr 12')).to eq(%w[szkola 12])
    end

    it 'handles nil, blank and text with nothing left' do
      expect(described_class.tokens(nil)).to eq([])
      expect(described_class.tokens('   ')).to eq([])
      expect(described_class.tokens('Urząd Miasta')).to eq([])
    end

    it 'does not repeat a word' do
      expect(described_class.tokens('Leszno Leszno')).to eq(%w[leszno])
    end
  end

  describe '.same_word?' do
    it 'matches equal words' do
      expect(described_class.same_word?('leszno', 'leszno')).to be(true)
    end

    it 'matches Polish inflected forms of the same word' do
      expect(described_class.same_word?('leszna', 'leszno')).to be(true)
      expect(described_class.same_word?('krakowa', 'krakow')).to be(true)
      expect(described_class.same_word?('zolcinskiego', 'zolcinski')).to be(true)
    end

    it 'does not match different words' do
      expect(described_class.same_word?('leszno', 'krakow')).to be(false)
      expect(described_class.same_word?('compiex', 'complex')).to be(false)
      expect(described_class.same_word?('jan', 'janusz')).to be(false)
    end

    it 'needs at least 4 letters for an inexact match' do
      expect(described_class.same_word?('kw', 'kwa')).to be(false)
      expect(described_class.same_word?('ala', 'alan')).to be(false)
    end
  end

  describe '.score' do
    it 'is 1 for the same words' do
      expect(described_class.score(%w[leszno], %w[leszno])).to eq(1.0)
    end

    it 'counts how much of the query and of the candidate is covered' do
      # query fully covered (0.6 * 1) and half of the candidate (0.4 * 0.5)
      expect(described_class.score(%w[zolcinski], %w[wojciech zolcinski])).to be_within(0.001).of(0.8)
    end

    it 'is 0 when nothing matches or a side is empty' do
      expect(described_class.score(%w[leszno], %w[krakow])).to eq(0.0)
      expect(described_class.score([], %w[krakow])).to eq(0.0)
      expect(described_class.score(%w[krakow], [])).to eq(0.0)
    end

    it 'uses each candidate word only once' do
      expect(described_class.score(%w[anna anna], %w[anna nowak])).to be < 1.0
    end
  end
end
