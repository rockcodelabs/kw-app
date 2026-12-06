# == Schema Information
#
# Table name: sale_announcements
#
#  id                      :bigint           not null, primary key
#  archived                :boolean          default(FALSE), not null
#  description             :text
#  expires_at              :datetime         not null
#  expiry_reminder_sent_at :datetime
#  name                    :string           not null
#  price                   :float
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  user_id                 :bigint
#
# Indexes
#
#  index_sale_announcements_on_expires_at  (expires_at)
#  index_sale_announcements_on_user_id     (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
module Olx
  class SaleAnnouncementRecord < ActiveRecord::Base
    self.table_name = 'sale_announcements'

    belongs_to :user, class_name: 'Db::User', foreign_key: 'user_id'

    validates :name, presence: true

    has_many :photos, as: :uploadable, class_name: 'Storage::UploadRecord', dependent: :destroy
    has_many :comments, as: :commentable, class_name: 'Messaging::CommentRecord', dependent: :destroy

    accepts_nested_attributes_for :photos, reject_if: proc { |attributes| attributes[:file].blank? }

    NEW_FOR = 7.days
    LIFETIME = 90.days
    REMINDER_BEFORE = 14.days
    SORTS = {
      'newest' => 'sale_announcements.updated_at DESC, sale_announcements.id DESC',
      'price_asc' => 'sale_announcements.price ASC NULLS LAST, sale_announcements.id DESC',
      'price_desc' => 'sale_announcements.price DESC NULLS LAST, sale_announcements.id DESC'
    }.freeze

    before_validation :set_initial_expiry, on: :create
    before_save :renew_expiry, if: -> { archived_changed?(from: true, to: false) }

    # Listed on the main page: not archived by the owner and not past its 90 days.
    scope :current, -> { where(archived: false).where('sale_announcements.expires_at > ?', Time.current) }
    # The archive: archived by the owner (nieaktualne) or past its 90 days (przeterminowane).
    scope :outdated, -> { where(archived: true).or(where('sale_announcements.expires_at <= ?', Time.current)) }
    scope :needing_expiry_reminder, lambda {
      current.where(expiry_reminder_sent_at: nil)
             .where.not(user_id: nil)
             .where('sale_announcements.expires_at <= ?', REMINDER_BEFORE.from_now)
    }
    scope :matching, lambda { |query|
      next all if query.blank?

      where(
        "sale_announcements.name ILIKE :q OR " \
        "regexp_replace(sale_announcements.description, '<[^>]*>', ' ', 'g') ILIKE :q",
        q: "%#{sanitize_sql_like(query.to_s.strip)}%"
      )
    }
    scope :sorted_by, ->(key) { order(Arel.sql(SORTS.fetch(key.to_s, SORTS['newest']))) }

    def primary_photo
      photos.first
    end

    def recent?
      created_at > NEW_FOR.ago
    end

    # :archived (nieaktualne, set by the owner), :expired (przeterminowane, 90 days passed) or :current.
    def status
      return :archived if archived?
      return :expired if expires_at <= Time.current

      :current
    end

    def outdated?
      status != :current
    end

    def days_left
      [((expires_at - Time.current) / 1.day).ceil, 0].max
    end

    # Starts a new 90 days, also for an announcement that is only past its date, not archived. Reloads first so a
    # reminder mark written meanwhile (the daily cron) is not mistaken for "unchanged" and is always cleared.
    def renew!
      reload.update!(archived: false, expires_at: LIFETIME.from_now, expiry_reminder_sent_at: nil)
    end

    def image_photos
      photos.select { |photo| photo.content_type.to_s.start_with?('image') }
    end

    def document_files
      photos.reject { |photo| photo.content_type.to_s.start_with?('image') }
    end

    def cover_photo
      image_photos.first
    end

    private

    def set_initial_expiry
      self.expires_at ||= LIFETIME.from_now
    end

    def renew_expiry
      self.expires_at = LIFETIME.from_now
      self.expiry_reminder_sent_at = nil
    end
  end
end
