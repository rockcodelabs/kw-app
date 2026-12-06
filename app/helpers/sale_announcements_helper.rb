# frozen_string_literal: true

module SaleAnnouncementsHelper
  def sale_announcement_price(announcement)
    return 'Cena do uzgodnienia' if announcement.price.blank?

    "#{number_with_precision(announcement.price, precision: 2, strip_insignificant_zeros: true, delimiter: ' ')} zł"
  end

  # The :card version only exists for photos processed after it was introduced (or recreated with
  # `rake olx:recreate_card_versions`); older photos fall back to the :medium thumbnail.
  def sale_photo_image(photo, alt:, **options)
    image_tag photo.file.card.url, alt: alt,
                                   onerror: "this.onerror=null;this.src='#{j(photo.file.medium.url.to_s)}'", **options
  end

  # Messages go through the internal inbox, which is limited to active members and lists only visible, active users.
  def can_message_seller?(announcement)
    seller = announcement.user
    return false if announcement.outdated? || !user_signed_in? || seller.nil? || seller == current_user

    can?(:create, Mailboxer::Conversation) && listed_in_inbox?(seller)
  end

  def listed_in_inbox?(seller)
    seller.kw_id.present? && !seller.hide? && seller.active?
  end
end
