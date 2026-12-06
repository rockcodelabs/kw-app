# == Schema Information
#
# Table name: sale_announcements
#
#  id          :bigint           not null, primary key
#  archived    :boolean          default(FALSE), not null
#  description :text
#  name        :string           not null
#  price       :float
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  user_id     :bigint
#
# Indexes
#
#  index_sale_announcements_on_user_id  (user_id)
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
    SORTS = {
      'newest' => 'sale_announcements.updated_at DESC, sale_announcements.id DESC',
      'price_asc' => 'sale_announcements.price ASC NULLS LAST, sale_announcements.id DESC',
      'price_desc' => 'sale_announcements.price DESC NULLS LAST, sale_announcements.id DESC'
    }.freeze

    scope :visible_to, lambda { |user|
      active = where(archived: false)
      user ? active.or(where(user: user, archived: true)) : active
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

    def image_photos
      photos.select { |photo| photo.content_type.to_s.start_with?('image') }
    end

    def document_files
      photos.reject { |photo| photo.content_type.to_s.start_with?('image') }
    end

    def cover_photo
      image_photos.first
    end
  end
end
