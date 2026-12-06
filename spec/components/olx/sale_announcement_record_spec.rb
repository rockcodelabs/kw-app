# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Olx::SaleAnnouncementRecord do
  let(:user) { create(:user) }

  def announcement(attrs = {})
    described_class.create!({ name: 'Ogłoszenie', user: user }.merge(attrs))
  end

  describe '.visible_to' do
    let(:other) { create(:user) }
    let!(:active) { announcement(name: 'Aktywne') }
    let!(:own_archived) { announcement(name: 'Moje stare', archived: true) }
    let!(:foreign_archived) { announcement(name: 'Cudze stare', archived: true, user: other) }

    it 'shows guests only active announcements' do
      expect(described_class.visible_to(nil)).to contain_exactly(active)
    end

    it 'adds the user\'s own archived announcements, but nobody else\'s' do
      expect(described_class.visible_to(user)).to contain_exactly(active, own_archived)
    end
  end

  describe 'deleting' do
    it 'removes its comments' do
      record = announcement
      Messaging::CommentRecord.create!(commentable: record, user: user, body: 'Ile?')

      expect { record.destroy }.to change(Messaging::CommentRecord, :count).by(-1)
    end
  end

  describe '.matching' do
    it 'matches the name case-insensitively' do
      match = announcement(name: 'Czekan PETZL')
      announcement(name: 'Lina')

      expect(described_class.matching('petzl')).to contain_exactly(match)
    end

    it 'matches the description text but not its HTML tags' do
      match = announcement(name: 'Plecak', description: '<div>Prawie nowy <strong>kask</strong></div>')

      expect(described_class.matching('kask')).to contain_exactly(match)
      expect(described_class.matching('strong')).to be_empty
    end

    it 'treats % and _ literally' do
      match = announcement(name: 'Rabat 50% na linę')
      announcement(name: 'Rabat 500 zł')

      expect(described_class.matching('50%')).to contain_exactly(match)
    end

    it 'returns everything for a blank query' do
      records = [announcement, announcement]

      expect(described_class.matching('  ')).to match_array(records)
    end
  end

  describe '.sorted_by' do
    let!(:cheap) { announcement(name: 'a', price: 10) }
    let!(:dear) { announcement(name: 'b', price: 100) }
    let!(:unpriced) { announcement(name: 'c', price: nil) }

    it 'sorts by price ascending with unpriced last' do
      expect(described_class.sorted_by('price_asc')).to eq([cheap, dear, unpriced])
    end

    it 'sorts by price descending with unpriced last' do
      expect(described_class.sorted_by('price_desc')).to eq([dear, cheap, unpriced])
    end

    it 'falls back to newest for an unknown key' do
      cheap.touch

      expect(described_class.sorted_by('DROP TABLE').first).to eq(cheap)
    end
  end
end
