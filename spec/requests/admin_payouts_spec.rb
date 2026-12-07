# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin P24 payouts', type: :request do
  let(:donation) { Charity::DonationRecord.create!(description: 'Darowizna na serwis', cost: 900) }
  let!(:payment) do
    create(:payment, :prepaid, amount: 900, payable: donation,
                               payout_batch_number: '35337844', p24_transaction_id: 'M04047-49262',
                               p24_amount: 90_000, p24_paid_at: Time.zone.parse('2026-11-11 18:03'))
  end
  let!(:second_payment) do
    create(:payment, :prepaid, amount: 600, payout_batch_number: '35337844', p24_transaction_id: 'M04059-03548',
                               p24_amount: 60_000, p24_paid_at: Time.zone.parse('2026-11-20 14:56'))
  end
  let!(:other_batch_payment) do
    create(:payment, :prepaid, amount: 100, payout_batch_number: '35400001', p24_transaction_id: 'M05000-1',
                               p24_amount: 10_000, p24_paid_at: Time.zone.parse('2026-12-01 10:00'))
  end

  def upload(content)
    file = Tempfile.new(['p24', '.csv'])
    file.binmode
    file.write(content)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, 'text/csv')
  end

  describe 'access' do
    it 'redirects anonymous visitors' do
      get admin_payouts_path

      expect(response).to redirect_to(root_url).or redirect_to(new_user_session_path)
    end

    %w[office events donations].each do |role|
      it "denies the #{role} role" do
        sign_in_with_roles(role)

        get admin_payouts_path

        expect(response).to redirect_to(root_url)
      end
    end

    it 'does not import for a non-admin' do
      sign_in_with_roles('office')

      expect do
        post admin_payouts_path, params: { file: upload(p24_export([{ session_id: payment.dotpay_id, batch: '999' }])) }
      end.not_to(change { payment.reload.payout_batch_number })
    end
  end

  describe 'GET /admin/payouts' do
    before { sign_in_admin }

    it 'lists batches with payment count and gross sum' do
      get admin_payouts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('35337844', '35400001')
      expect(response.body).to include('1 500,00')
    end

    it 'links every batch to its details' do
      get admin_payouts_path

      expect(response.body).to include(admin_payout_path('35337844'))
    end
  end

  describe 'GET /admin/payouts/:id' do
    before { sign_in_admin }

    it 'lists the payments of the batch with P24 id, amount and what they paid for' do
      get admin_payout_path('35337844')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('M04047-49262', 'M04059-03548', 'Darowizna na serwis', '900,00')
    end

    it 'does not list payments of other batches' do
      get admin_payout_path('35337844')

      expect(response.body).not_to include('M05000-1')
    end

    it 'redirects back to the list for an unknown batch' do
      get admin_payout_path('0000')

      expect(response).to redirect_to(admin_payouts_path)
    end
  end

  describe 'POST /admin/payouts' do
    before { sign_in_admin }

    let(:fresh_payment) { create(:payment, :prepaid, amount: 600) }

    it 'imports the file and shows the summary' do
      post admin_payouts_path, params: { file: upload(p24_export([{ session_id: fresh_payment.dotpay_id, amount: 60_000, batch: '777' }])) }

      expect(response).to have_http_status(:ok)
      expect(fresh_payment.reload.payout_batch_number).to eq('777')
      expect(response.body).to include('Zaimportowano')
    end

    it 'lists rows that match no payment' do
      post admin_payouts_path, params: { file: upload(p24_export([{ session_id: 'a' * 26, transaction_id: 'M9-9' }])) }

      expect(response.body).to include('M9-9')
    end

    it 'asks for a file when none is given' do
      post admin_payouts_path

      expect(response).to redirect_to(admin_payouts_path)
      expect(flash[:alert]).to be_present
    end

    it 'rejects a file that is not a P24 export' do
      post admin_payouts_path, params: { file: upload("a\tb\n1\t2\n") }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Przelewy24')
    end
  end
end
