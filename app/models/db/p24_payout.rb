# frozen_string_literal: true

# == Schema Information
#
# Table name: p24_payouts
#
#  id             :bigint           not null, primary key
#  number         :string           not null (P24 operation number, e.g. M80031-27900), unique
#  account_id     :string           not null (Dotpay account id from the config)
#  category       :string           (fees, trainings, ...)
#  amount         :integer          not null (paid to the bank, grosze)
#  gross          :integer          (sum of the payments in the payout window, grosze)
#  refunds        :integer          (refunds in the window, grosze)
#  payments_count :integer
#  payout_at      :datetime         not null (cut-off, creation_datetime in the API)
#  executed_at    :datetime
#  reconciled     :boolean          (payments sum minus commission and refunds matches the payout)
#  synced_at      :datetime
#
module Db
  class P24Payout < ActiveRecord::Base
    self.table_name = 'p24_payouts'

    has_many :payments, class_name: 'Db::Payment', foreign_key: :payout_batch_number, primary_key: :number,
                        inverse_of: false

    validates :number, :account_id, :payout_at, presence: true
    validates :amount, presence: true
    validates :number, uniqueness: true

    scope :newest_first, -> { order(payout_at: :desc, id: :desc) }

    # What P24 kept: commission on the payments, after refunds (grosze).
    def commission
      gross - refunds - amount
    end
  end
end
