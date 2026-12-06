# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Giełda Klubowa expiry reminder' do
  include ActiveSupport::Testing::TimeHelpers

  let(:owner) { create(:user, first_name: 'Anna') }

  def announcement(days_left:, **attrs)
    Olx::SaleAnnouncementRecord.create!({ name: 'Czekan Petzl', user: owner }.merge(attrs)).tap do |record|
      record.update_columns(expires_at: days_left.days.from_now - 1.minute)
    end
  end

  describe Olx::SaleAnnouncementMailer do
    let(:record) { announcement(days_left: 13) }
    let(:mail) { described_class.expiring(record) }

    it 'is addressed to the owner, from the club office, and names the announcement' do
      expect(mail.to).to eq([owner.email])
      expect(mail.from).to eq(['biuro@kw.krakow.pl'])
      expect(mail.subject).to eq('Twoje ogłoszenie w Giełdzie Klubowej wygasa: Czekan Petzl')
    end

    it 'says when it expires, how to keep it, and links to the announcement' do
      body = mail.body.decoded

      expect(body).to include('Cześć Anna', 'Czekan Petzl', 'za 13 dni')
      expect(body).to include('Przedłuż ważność', 'Nieaktualne i przeterminowane')
      expect(body).to include(Rails.application.routes.url_helpers.olx_sale_announcement_path(record))
    end

    it 'uses the singular for one day' do
      expect(described_class.expiring(announcement(days_left: 1)).body.decoded).to include('za 1 dzień')
    end
  end

  describe Olx::SaleAnnouncementExpiryReminder do
    before { ActiveJob::Base.queue_adapter = :test }

    it 'mails each announcement that expires within 14 days, once, and marks it' do
      soon = announcement(days_left: 5)
      announcement(days_left: 40)

      expect { described_class.call }.to have_enqueued_mail(Olx::SaleAnnouncementMailer, :expiring).once.with(soon)
      expect(soon.reload.expiry_reminder_sent_at).to be_within(5.seconds).of(Time.current)
    end

    it 'does not mail the same announcement on the next daily run' do
      announcement(days_left: 5)
      described_class.call

      expect { described_class.call }.not_to have_enqueued_mail(Olx::SaleAnnouncementMailer, :expiring)
    end

    it 'mails again after the announcement was renewed and is about to expire again' do
      record = announcement(days_left: 5)
      described_class.call
      record.renew! # the in-memory copy still has no reminder mark: renew! must clear the stored one anyway
      record.update_columns(expires_at: 3.days.from_now)

      expect { described_class.call }.to have_enqueued_mail(Olx::SaleAnnouncementMailer, :expiring).once
    end

    it 'does not mail archived or already expired announcements' do
      announcement(days_left: 5, archived: true)
      announcement(days_left: -2)

      expect { described_class.call }.not_to have_enqueued_mail(Olx::SaleAnnouncementMailer, :expiring)
    end

    it 'does not change updated_at, which orders the list' do
      record = announcement(days_left: 5)
      record.update_columns(updated_at: 30.days.ago)

      described_class.call

      expect(record.reload.updated_at).to be_within(1.second).of(30.days.ago)
    end

    it 'does not mark an announcement as reminded when queueing the mail fails' do
      record = announcement(days_left: 5)
      allow(Olx::SaleAnnouncementMailer).to receive(:expiring).and_raise(StandardError, 'queue down')

      expect { described_class.call }.to raise_error(StandardError, 'queue down')
      expect(record.reload.expiry_reminder_sent_at).to be_nil
    end

    it 'sends the first mail to owners of old announcements as soon as the migration gave them their 14 days' do
      # what the migration does for an announcement older than 90 days: now + 14 days
      old = announcement(days_left: 0)
      old.update_columns(expires_at: 14.days.from_now, created_at: 200.days.ago)

      expect { described_class.call }.to have_enqueued_mail(Olx::SaleAnnouncementMailer, :expiring).once.with(old)
    end

    it 'counts the candidates without mailing anyone (DRY_RUN)' do
      announcement(days_left: 5)

      expect(described_class.candidates.count).to eq(1)
      expect { described_class.candidates.count }.not_to have_enqueued_mail
    end
  end
end
