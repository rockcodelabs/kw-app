# frozen_string_literal: true

module Olx
  # Sends the "your announcement expires soon" mail once per validity period and remembers it, so a repeated run
  # never mails the same announcement twice (renewing the announcement resets the mark).
  #
  # NOT scheduled (decided 2026-12-06): run `bin/rake send_sale_announcement_expiry_reminders` by hand, or add it to
  # config/crontab and config/schedule.rb (e.g. `0 9 * * *`) to send the reminders automatically.
  class SaleAnnouncementExpiryReminder
    def self.candidates
      Olx::SaleAnnouncementRecord.needing_expiry_reminder.includes(:user)
    end

    def self.call
      candidates.find_each do |announcement|
        Olx::SaleAnnouncementMailer.expiring(announcement).deliver_later
        # update_columns: the reminder must not bump updated_at, which orders the list
        announcement.update_columns(expiry_reminder_sent_at: Time.current)
      end
    end
  end
end
