# frozen_string_literal: true

# Przelewy24 pays our money out in batches ("paczki"). The panel export of transactions tells which batch every
# transaction was paid out in. We store that next to the payment so the admin can see what each transfer to the
# bank account consists of (Admin > Wyplaty P24). All columns are filled by the CSV import, never by the payment flow.
# p24_amount is in grosze, exactly as in the export.
class AddPayoutBatchToPayments < ActiveRecord::Migration[7.0]
  def change
    add_column :payments, :payout_batch_number, :string
    add_column :payments, :p24_transaction_id, :string
    add_column :payments, :p24_amount, :integer
    add_column :payments, :p24_paid_at, :datetime
    add_index :payments, :payout_batch_number
  end
end
