# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Olx::SaleAnnouncementRecord do
  let(:user) { create(:user) }

  def announcement(attrs = {})
    described_class.create!({ name: 'Ogłoszenie', user: user }.merge(attrs))
  end

  describe 'validity (90 days)' do
    include ActiveSupport::Testing::TimeHelpers

    it 'expires 90 days after it is added' do
      freeze_time do
        expect(announcement.expires_at).to be_within(1.second).of(90.days.from_now)
      end
    end

    describe 'scopes' do
      let!(:fresh) { announcement(name: 'Swieze') }
      let!(:archived) { announcement(name: 'Zarchiwizowane', archived: true) }
      let!(:expired) { announcement(name: 'Przeterminowane').tap { |a| a.update_columns(expires_at: 1.minute.ago) } }
      let!(:archived_and_expired) do
        announcement(name: 'Oba', archived: true).tap { |a| a.update_columns(expires_at: 1.day.ago) }
      end

      it '.current is only what is neither archived nor past its date' do
        expect(described_class.current).to contain_exactly(fresh)
      end

      it '.outdated is the archived plus the expired, each once' do
        expect(described_class.outdated).to contain_exactly(archived, expired, archived_and_expired)
      end

      it 'current and outdated never overlap and cover everything' do
        expect(described_class.current.pluck(:id) & described_class.outdated.pluck(:id)).to be_empty
        expect(described_class.current.count + described_class.outdated.count).to eq(described_class.count)
      end

      it 'switches exactly at the expiry time' do
        boundary = announcement(name: 'Granica')
        freeze_time do
          boundary.update_columns(expires_at: 1.second.from_now)
          expect(described_class.current).to include(boundary)
          travel 2.seconds
          expect(described_class.current).not_to include(boundary)
          expect(described_class.outdated).to include(boundary)
        end
      end
    end

    describe '#status' do
      it 'tells current, archived and expired apart (a manual archive wins over expiry)' do
        expect(announcement.status).to eq(:current)
        expect(announcement(archived: true).status).to eq(:archived)
        expect(announcement.tap { |a| a.update_columns(expires_at: 1.day.ago) }.status).to eq(:expired)
        expect(announcement(archived: true).tap { |a| a.update_columns(expires_at: 1.day.ago) }.status).to eq(:archived)
      end

      it '#outdated? is true for archived and expired' do
        expect(announcement).not_to be_outdated
        expect(announcement(archived: true)).to be_outdated
        expect(announcement.tap { |a| a.update_columns(expires_at: 1.day.ago) }).to be_outdated
      end
    end

    describe '#days_left' do
      it 'counts whole days, rounding up, and never goes below 0' do
        record = announcement
        record.update_columns(expires_at: 2.days.from_now - 1.hour)
        expect(record.days_left).to eq(2)
        record.update_columns(expires_at: 3.days.ago)
        expect(record.days_left).to eq(0)
      end
    end

    describe '#renew!' do
      it 'brings an expired announcement back for another 90 days and allows a new reminder' do
        record = announcement.tap { |a| a.update_columns(expires_at: 2.days.ago, expiry_reminder_sent_at: 20.days.ago) }

        freeze_time do
          record.renew!
          expect(record.reload.expires_at).to be_within(1.second).of(90.days.from_now)
          expect(record.expiry_reminder_sent_at).to be_nil
          expect(record.status).to eq(:current)
        end
      end

      it 'also reactivates an announcement archived by the owner' do
        record = announcement(archived: true)

        record.renew!

        expect(record.reload).to have_attributes(archived: false, status: :current)
      end
    end

    it 'starts a new 90 days when archived is switched back to false through a normal update' do
      record = announcement(archived: true).tap { |a| a.update_columns(expires_at: 1.day.ago) }

      record.update!(archived: false)

      expect(record.expires_at).to be > 89.days.from_now
    end

    it 'does not extend the validity when the announcement is merely edited' do
      record = announcement
      record.update_columns(expires_at: 5.days.from_now)

      record.update!(name: 'Nowa nazwa', price: 10)

      expect(record.reload.expires_at).to be_within(1.second).of(5.days.from_now)
    end
  end

  describe '.needing_expiry_reminder' do
    def with_expiry(in_days, **attrs)
      announcement(**attrs).tap { |a| a.update_columns(expires_at: in_days.days.from_now) }
    end

    it 'is everything current that expires within 14 days and was not reminded yet' do
      soon = with_expiry(13)
      boundary = with_expiry(14)
      with_expiry(15)
      with_expiry(60)

      expect(described_class.needing_expiry_reminder).to contain_exactly(soon, boundary)
    end

    it 'skips announcements already reminded, archived, expired or without an owner' do
      with_expiry(5).update_columns(expiry_reminder_sent_at: 1.day.ago)
      with_expiry(5, archived: true)
      with_expiry(-1)
      with_expiry(5).update_columns(user_id: nil)

      expect(described_class.needing_expiry_reminder).to be_empty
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
