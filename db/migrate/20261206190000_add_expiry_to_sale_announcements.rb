# frozen_string_literal: true

# Announcements in Giełda Klubowa are valid for 90 days and then move to the archive until the owner renews them.
#
# Existing announcements get their last change + 90 days, but never less than 14 days from the deploy, so nothing
# disappears from the list the day this ships and the owners have time to renew (the reminder e-mail is sent 14
# days before expiry, once Olx::SaleAnnouncementExpiryReminder is scheduled).
class AddExpiryToSaleAnnouncements < ActiveRecord::Migration[7.0]
  def up
    add_column :sale_announcements, :expires_at, :datetime
    add_column :sale_announcements, :expiry_reminder_sent_at, :datetime

    execute <<~SQL.squish
      UPDATE sale_announcements
      SET expires_at = GREATEST(updated_at + INTERVAL '90 days', NOW() + INTERVAL '14 days')
    SQL

    change_column_null :sale_announcements, :expires_at, false
    add_index :sale_announcements, :expires_at
  end

  def down
    remove_index :sale_announcements, :expires_at
    remove_column :sale_announcements, :expiry_reminder_sent_at
    remove_column :sale_announcements, :expires_at
  end
end
