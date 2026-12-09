# frozen_string_literal: true

# The year of the membership fee the candidate chose to pay in the application (current or next year).
# NULL means "not chosen": such profiles count as the current year.
class AddFeeYearToProfiles < ActiveRecord::Migration[7.0]
  def change
    add_column :profiles, :fee_year, :integer
  end
end
