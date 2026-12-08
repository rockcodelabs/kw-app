# frozen_string_literal: true

# One row per Przelewy24 payout (money transferred to the club's bank account), read from the legacy Dotpay API
# (operations of type "payout") by Payments::Operation::SyncPayouts. Payments are linked to it through
# payments.payout_batch_number = p24_payouts.number, only when the payout reconciles (see the operation).
# Amounts are in grosze.
class CreateP24Payouts < ActiveRecord::Migration[7.0]
  def change
    create_table :p24_payouts do |t|
      t.string :number, null: false
      t.string :account_id, null: false
      t.string :category
      t.integer :amount, null: false
      t.integer :gross, null: false, default: 0
      t.integer :refunds, null: false, default: 0
      t.integer :payments_count, null: false, default: 0
      t.datetime :payout_at, null: false
      t.datetime :executed_at
      t.boolean :reconciled, null: false, default: false
      t.datetime :synced_at
      t.timestamps
    end
    add_index :p24_payouts, :number, unique: true
    add_index :p24_payouts, %i[account_id payout_at]
  end
end
