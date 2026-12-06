# frozen_string_literal: true

module Olx
  # Mail to the owner of a Giełda Klubowa announcement that expires soon (see
  # SaleAnnouncementRecord::REMINDER_BEFORE). Sent once per validity period by
  # `rake send_sale_announcement_expiry_reminders`
  # (not scheduled yet, see Olx::SaleAnnouncementExpiryReminder).
  class SaleAnnouncementMailer < ApplicationMailer
    append_view_path 'app/components/'

    def expiring(announcement)
      @announcement = announcement
      @days_left = announcement.days_left

      mail(
        to: announcement.user.email,
        from: 'biuro@kw.krakow.pl',
        subject: "Twoje ogłoszenie w Giełdzie Klubowej wygasa: #{announcement.name}"
      )
    end
  end
end
