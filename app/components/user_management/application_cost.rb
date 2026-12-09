require 'results'

module UserManagement
  class ApplicationCost
    class << self
      def for(profile:)
        return Failure.new(:not_found) if profile.nil?

        return UserManagement::Cost.new(year_fee: 0, first_fee: 50, plastic: profile.plastic) if profile.acomplished_courses.include?('basic_kw')
        return UserManagement::Cost.new(year_fee: 0, first_fee: 50, plastic: profile.plastic) if profile.acomplished_courses.include?('cave_kw')
        return UserManagement::Cost.new(year_fee: year_fee(profile), first_fee: 0, plastic: profile.plastic) if profile.acomplished_courses.include?('instructors')
        return UserManagement::Cost.new(year_fee: year_fee(profile), first_fee: 0, plastic: profile.plastic) if profile.acomplished_courses.include?('other_club')

        UserManagement::Cost.new(year_fee: year_fee(profile), first_fee: 50, plastic: profile.plastic)
      end

      private

      # Uchwała Zarządu 2/11/2021 pkt 4: osoby zapisujące się między 1 września a 31 grudnia płacą obniżoną składkę
      # (75 zł, 50 zł dla młodzieży i emerytów). Obniżka dotyczy tylko roku bieżącego, za rok następny jest pełna składka.
      def year_fee(profile)
        reduced = reduced_fee_period?(profile)

        if profile && (profile.youth? || profile.retired?)
          reduced ? 50 : 100
        else
          reduced ? 75 : 150
        end
      end

      def reduced_fee_period?(profile)
        today = Date.current
        return false unless chosen_year(profile) == today.year

        today.between?(Date.new(today.year, 9, 1), Date.new(today.year, 12, 31))
      end

      def chosen_year(profile)
        ::Membership::FeeYear.resolve(profile.try(:fee_year))
      end
    end
  end
end
