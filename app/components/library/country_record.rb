# frozen_string_literal: true

# == Schema Information
#
# Table name: library_countries
#
#  id         :bigint           not null, primary key
#  code       :string(2)        not null
#  name       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
module Library
  # A country the librarian added on top of the fixed Library::Catalog::COUNTRIES list. `code` is the ISO 3166-1
  # alpha-2 code: it gives the flag and the two letters of the country label.
  class CountryRecord < ActiveRecord::Base
    self.table_name = 'library_countries'

    # The lists are read for every flag on a page, so they are kept for a few seconds (not in the tests).
    CACHE_SECONDS = Rails.env.test? ? 0 : 30

    before_validation { self.name = name.to_s.squish; self.code = code.to_s.strip.upcase }

    validates :name, presence: { message: 'nie może być puste' }, length: { maximum: 60, message: 'jest za długa' },
                     format: { without: /[,;]/, message: 'nie może zawierać przecinka ani średnika', allow_blank: true }
    validates :code, format: { with: /\A[A-Z]{2}\z/, message: 'to dwie litery, np. IS' }
    validate :name_and_code_not_in_builtin_list
    validates :name, uniqueness: { case_sensitive: false, message: 'już istnieje' }
    validates :code, uniqueness: { message: 'jest już używany' }

    after_commit :reset_cache

    # [[name, 'CODE'], ...] ordered by name.
    def self.pairs
      @pairs = nil if @pairs_at.nil? || Time.current - @pairs_at >= CACHE_SECONDS
      return @pairs if @pairs

      @pairs_at = Time.current
      @pairs = order(:name).pluck(:name, :code)
    end

    def self.names
      pairs.map(&:first)
    end

    def self.code_for(name)
      pairs.find { |entry| entry.first == name }&.last
    end

    def self.reset_cache
      @pairs = nil
      @pairs_at = nil
    end

    private

    def reset_cache
      self.class.reset_cache
    end

    def name_and_code_not_in_builtin_list
      errors.add(:name, 'już istnieje') if Catalog::COUNTRIES.any? { |known| known.casecmp?(name.to_s) }
      errors.add(:code, 'jest już używany') if Label::Flags::CODES.value?(code.to_s.downcase)
    end
  end
end
