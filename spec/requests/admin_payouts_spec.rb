# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin P24 payouts', type: :request do
  let(:donation) { Charity::DonationRecord.create!(description: 'Darowizna na serwis', cost: 900) }
  let!(:payout) do
    Db::P24Payout.create!(number: 'M80031-27900', account_id: '216756', category: 'trainings', amount: 147_915, gross: 150_000,
                          refunds: 0, payments_count: 2, payout_at: Time.zone.parse('2026-11-30 22:59:59'), reconciled: true,
                          synced_at: Time.zone.parse('2026-12-02 05:45:00'))
  end
  let!(:other_payout) do
    Db::P24Payout.create!(number: 'M80030-60285', account_id: '447543', category: 'fees', amount: 10_000, gross: 90_000,
                          payments_count: 3, payout_at: Time.zone.parse('2026-09-30 22:59:59'), reconciled: false)
  end
  let!(:payment) do
    create(:payment, :prepaid, amount: 900, payable: donation, payout_batch_number: 'M80031-27900',
                               p24_transaction_id: 'M04047-49262', p24_amount: 90_000, p24_paid_at: Time.zone.parse('2026-11-11 18:03'))
  end
  let!(:second_payment) do
    create(:payment, :prepaid, amount: 600, payout_batch_number: 'M80031-27900', p24_transaction_id: 'M04059-03548',
                               p24_amount: 60_000, p24_paid_at: Time.zone.parse('2026-11-20 14:56'))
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

    it 'has no upload any more' do
      expect { Rails.application.routes.recognize_path('/admin/payouts', method: :post) }.to raise_error(ActionController::RoutingError)
    end
  end

  describe 'GET /admin/payouts' do
    before { sign_in_admin }

    it 'lists the payouts with amounts, category and reconciliation status' do
      get admin_payouts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('M80031-27900', 'M80030-60285', 'Szkolenia', '1 479,15 zł', '1 500,00 zł', 'zgodna', 'niezgodna')
    end

    it 'shows the commission of a reconciled payout' do
      get admin_payouts_path

      expect(response.body).to include('20,85 zł')
    end

    it 'links every payout to its details' do
      get admin_payouts_path

      expect(response.body).to include(admin_payout_path('M80031-27900'))
    end

    it 'shows the last synchronisation time' do
      get admin_payouts_path

      expect(response.body).to include('2026-12-02 06:45')
    end

    it 'shows how many online payments are connected to a payout' do
      get admin_payouts_path

      expect(response.body).to include('Płatności online (zapłacone): 2, w tym powiązane z wypłatą: 2')
    end

    it 'filters by account' do
      get admin_payouts_path(category: 'fees')

      expect(response.body).to include('M80030-60285')
      expect(response.body).not_to include('M80031-27900')
    end

    it 'says so when nothing was synced yet' do
      Db::P24Payout.delete_all

      get admin_payouts_path

      expect(response.body).to include('Brak wypłat')
    end
  end

  describe 'GET /admin/payouts/:id' do
    before { sign_in_admin }

    it 'lists the payments of a reconciled payout with P24 id, amount and what they paid for' do
      get admin_payout_path('M80031-27900')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('M04047-49262', 'M04059-03548', 'Darowizna na serwis', '900,00 zł')
    end

    it 'explains an unreconciled payout and lists no payments' do
      get admin_payout_path('M80030-60285')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('nie zgadza się')
      expect(response.body).not_to include('M04047-49262')
    end

    it 'redirects back to the list for an unknown payout' do
      get admin_payout_path('M0-0')

      expect(response).to redirect_to(admin_payouts_path)
    end
  end
end
