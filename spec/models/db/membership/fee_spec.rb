# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Db::Membership::Fee do
  let(:user) { create(:user, first_name: 'Albert', last_name: 'Ratajczak') }

  describe '#paid_amount' do
    it 'is the amount from the Przelewy24 import when the fee is paid' do
      fee = create(:membership_fee, :prepaid, kw_id: user.kw_id, cost: 200)
      fee.payment.update!(p24_amount: 12_500)

      expect(fee.paid_amount).to eq(125)
    end

    it 'keeps grosze' do
      fee = create(:membership_fee, :prepaid, kw_id: user.kw_id, cost: 150)
      fee.payment.update!(p24_amount: 15_050)

      expect(fee.paid_amount).to eq(150.5)
    end

    it 'is the fee cost when there is no Przelewy24 amount' do
      fee = create(:membership_fee, :prepaid, kw_id: user.kw_id, cost: 125)

      expect(fee.paid_amount).to eq(125)
    end

    it 'is the fee cost when the payment is not paid' do
      fee = create(:membership_fee, :unpaid, kw_id: user.kw_id, cost: 150)
      fee.payment.update!(p24_amount: 9_900)

      expect(fee.paid_amount).to eq(150)
    end
  end

  describe '#description' do
    it 'does not call the first fee of a new member a reactivation, even for 200 zl' do
      fee = create(:membership_fee, :prepaid, kw_id: user.kw_id, year: 2027, cost: 200)

      expect(fee.reactivation?).to eq(false)
      expect(fee.description).not_to include('reaktywacyjna')
    end

    it 'mentions the reactivation fee for a returning member (earlier fees, 200 zl)' do
      create(:membership_fee, :prepaid, kw_id: user.kw_id, year: 2022, cost: 150)
      fee = create(:membership_fee, :unpaid, kw_id: user.kw_id, year: 2026, cost: 200)

      expect(fee.reactivation?).to eq(true)
      expect(fee.description).to include('opłata reaktywacyjna')
    end

    it 'recognises the reactivation fee together with the plastic card' do
      create(:membership_fee, :prepaid, kw_id: user.kw_id, year: 2022, cost: 150)
      fee = create(:membership_fee, :unpaid, kw_id: user.kw_id, year: 2026, cost: 215, plastic: true)

      expect(fee.reactivation?).to eq(true)
    end

    it 'is a plain fee description for a regular fee' do
      create(:membership_fee, :prepaid, kw_id: user.kw_id, year: 2025, cost: 150)
      fee = create(:membership_fee, :unpaid, kw_id: user.kw_id, year: 2026, cost: 150)

      expect(fee.description).to eq(
        "Składka członkowska za rok 2026 od Albert Ratajczak nr legitymacji klubowej: #{user.kw_id}"
      )
    end
  end
end
