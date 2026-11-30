# frozen_string_literal: true

require 'rails_helper'

# Post-deploy critical flow: money. Dotpay callback, charge redirect, cash payment, refund.
RSpec.describe 'Payments flow', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }
  let(:events_user) { create(:user, :with_events_role, :with_membership, :with_profile) }

  let!(:course) do
    Training::Supplementary::CourseRecord.create!(
      name: 'Kurs lodowy', place: 'Kraków', state: :published, payment_type: :trainings, price_kw: 150
    )
  end
  let!(:sign_up) do
    Training::Supplementary::Repository.new.sign_up!(
      name: member.display_name, email: member.email, user_id: member.id, course_id: course.id, question: nil
    )
  end
  let(:payment) { sign_up.payment }

  # Finding G23 (accepted, fix after migration): the callback is not signed, so anyone who knows a dotpay_id can mark it paid.
  PENDING_G23_UNSIGNED = 'G23: unsigned Dotpay callback marks a payment paid'
  # Finding G23b: an unknown control value raises NoMethodError (HTTP 500) instead of a clean response.
  PENDING_G23_UNKNOWN = 'G23b: unknown control raises instead of answering cleanly'

  before { ActiveJob::Base.queue_adapter = :test }

  describe 'GET /payments/:id/charge for a missing payment' do
    it 'logs request context without logging the referrer URL' do
      allow(PaymentsController.logger).to receive(:warn).and_call_original
      missing_id = Db::Payment.maximum(:id).to_i + 1

      get charge_payment_path(missing_id), headers: {
        'Referer' => 'http://www.example.com/old-link?token=redacted-in-log',
        'X-Request-Id' => 'missing-payment-test'
      }

      expect(response).to have_http_status(:found)
      expect(PaymentsController.logger).to have_received(:warn).with({
        event: 'payment_charge_not_found', payment_id: missing_id.to_s,
        request_id: 'missing-payment-test', method: 'GET', signed_in: false, referrer: 'same_host'
      }.to_json)
    end
  end

  describe 'POST /api/payments/status (Dotpay callback)' do
    it 'marks a sign-up payment as prepaid and answers OK' do
      post status_api_payments_path, params: { control: payment.dotpay_id, operation_status: 'completed' }

      expect(response.body).to eq('OK')
      expect(payment.reload.state).to eq('prepaid')
    end

    it 'is idempotent when Dotpay repeats the callback' do
      2.times { post status_api_payments_path, params: { control: payment.dotpay_id, operation_status: 'completed' } }

      expect(response.body).to eq('OK')
      expect(payment.reload.state).to eq('prepaid')
    end

    it 'leaves the payment unpaid for a rejected operation and echoes the status' do
      post status_api_payments_path, params: { control: payment.dotpay_id, operation_status: 'rejected' }

      expect(response.body).to eq('rejected')
      expect(payment.reload.state).to eq('unpaid')
    end

    it 'marks a reservation payment as prepaid' do
      reservation = create(:reservation)
      reservation_payment = reservation.create_payment(dotpay_id: SecureRandom.hex(13))

      post status_api_payments_path, params: { control: reservation_payment.dotpay_id, operation_status: 'completed' }

      expect(response.body).to eq('OK')
      expect(reservation_payment.reload.state).to eq('prepaid')
    end

    it 'counts a callback-paid sign-up in the course income' do
      post status_api_payments_path, params: { control: payment.dotpay_id, operation_status: 'completed' }

      expect(course.reload.income_sum).to eq(150)
    end

    it 'answers cleanly for an unknown control value', pending: PENDING_G23_UNKNOWN do
      post status_api_payments_path, params: { control: 'does-not-exist', operation_status: 'completed' }

      expect(response).to have_http_status(:ok).or have_http_status(:not_found)
    end

    it 'rejects a completed callback without a valid signature', pending: PENDING_G23_UNSIGNED do
      post status_api_payments_path, params: { control: payment.dotpay_id, operation_status: 'completed', signature: 'bogus' }

      expect(payment.reload.state).to eq('unpaid')
    end
  end

  describe 'POST /api/payments/thank_you' do
    it 'redirects to /payments after a successful payment' do
      post thank_you_api_payments_path, params: { status: 'OK' }

      expect(response).to redirect_to(payments_path)
    end
  end

  describe 'GET charge (redirect to Dotpay)' do
    before { sign_in member }

    it 'stores the payment url and redirects to it' do
      url = 'https://ssl.dotpay.pl/test_payment/?pid=abc'
      creator = instance_double(Payments::CreatePayment, create: Success.new(payment_url: url))
      allow(Payments::CreatePayment).to receive(:new).with(payment: payment).and_return(creator)

      get charge_payment_path(payment)

      expect(response).to redirect_to(url)
      expect(payment.reload.payment_url).to eq(url)
    end

    it 'refuses when the course limit is already reached by paid sign-ups' do
      course.update!(open: false, limit: 1)
      other = Training::Supplementary::Repository.new.sign_up!(
        name: 'Ktoś', email: 'ktos@example.com', user_id: nil, course_id: course.id, question: nil
      )
      other.payment.update!(state: 'prepaid')
      expect(Payments::CreatePayment).not_to receive(:new)

      get charge_payment_path(payment)

      expect(response).to have_http_status(:redirect)
      expect(flash[:alert]).to eq('Limit zapisów został wykorzystany!')
    end
  end

  describe 'PUT mark_as_paid (cash)' do
    it 'lets an events user mark a payment as paid in cash' do
      sign_in events_user

      put mark_as_paid_payment_path(payment)

      payment.reload
      expect(payment.state).to eq('prepaid')
      expect(payment.cash).to be(true)
      expect(payment.cash_user_id).to eq(events_user.id)
    end

    it 'does not let a plain member mark a payment as paid' do
      sign_in member

      put mark_as_paid_payment_path(payment)

      expect(payment.reload.state).to eq('unpaid')
      expect(flash[:alert]).to eq('Nie masz uprawnień')
    end

    it 'does not let an anonymous visitor mark a payment as paid' do
      put mark_as_paid_payment_path(payment)

      expect(payment.reload.state).to eq('unpaid')
    end
  end

  describe 'POST refund' do
    it 'does not call Dotpay for an anonymous visitor' do
      expect(Payments::Dotpay::GetOperationRequest).not_to receive(:new)

      post refund_payment_path(payment)

      expect(response).to have_http_status(:redirect)
      expect(payment.reload.refunded_at).to be_nil
    end

    it 'does not call Dotpay for a plain member' do
      sign_in member
      expect(Payments::Dotpay::GetOperationRequest).not_to receive(:new)

      post refund_payment_path(payment)

      expect(flash[:alert]).to eq('Nie masz uprawnień')
      expect(payment.reload.refunded_at).to be_nil
    end

    it 'refunds through Dotpay for an events user' do
      sign_in events_user
      payment.update!(state: 'prepaid')
      lookup = instance_double(Payments::Dotpay::GetOperationRequest, execute: Success.new({ 'results' => [{ 'number' => 'OP1' }] }.to_json))
      refund = instance_double(Payments::Dotpay::RefundPaymentRequest, execute: Success.new)
      allow(Payments::Dotpay::GetOperationRequest).to receive(:new).with(code: payment.dotpay_id).and_return(lookup)
      allow(Payments::Dotpay::RefundPaymentRequest).to receive(:new).with(code: 'OP1').and_return(refund)

      post refund_payment_path(payment)

      expect(flash[:notice]).to eq('Zwrócono')
      expect(payment.reload.refunded_at).to be_present
    end
  end
end
