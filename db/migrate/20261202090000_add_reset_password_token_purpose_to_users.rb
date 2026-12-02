# frozen_string_literal: true

# Existing tokens have no purpose marker and keep the ordinary reset window.
class AddResetPasswordTokenPurposeToUsers < ActiveRecord::Migration[7.0]
  def change
    add_column :users, :reset_password_token_purpose, :string
  end
end
