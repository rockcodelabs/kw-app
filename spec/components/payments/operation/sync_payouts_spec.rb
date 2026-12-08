# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Payments::Operation::SyncPayouts do
  # In-memory stand-in for Payments::Dotpay::OperationsClient: operations are oldest first, 100 per page.
  class FakeOperationsClient
    include Dry::Monads[:result]

    attr_reader :requests

    def initialize(operations = {}, failure: nil)
      @operations = operations
      @failure = failure
      @requests = []
    end

    def page(account_id:, type:, status: nil, page: 1)
      @requests << [account_id, type, page]
      return Failure(@failure) if @failure

      list = @operations.fetch([account_id, type], [])
      Success(count: list.size, results: list.slice((page - 1) * 100, 100) || [])
    end
  end

  let(:account) { '216756' }
  let(:accounts) { { trainings: account } }
  let(:warsaw) { ActiveSupport::TimeZone['Europe/Warsaw'] }

  def stamp(text)
    warsaw.parse(text).strftime('%Y-%m-%dT%H:%M:%S.000000')
  end

  def payment_op(number:, control:, amount:, at:)
    { 'number' => number, 'type' => 'payment', 'status' => 'completed', 'amount' => format('%.2f', amount),
      'account_id' => account, 'control' => control, 'creation_datetime' => stamp(at) }
  end

  # What P24 pays out for a gross sum: 1.39% commission, minimum 0.30 PLN per payment (as seen in the real data).
  def net_of(gross, count = 1)
    gross - [(gross * 0.0139).round(2), 0.30 * count].max
  end

  def payout_op(number:, amount:, at:, status: 'completed')
    { 'number' => number, 'type' => 'payout', 'status' => status, 'amount' => format('%.2f', amount),
      'account_id' => account, 'creation_datetime' => stamp(at), 'status_datetime' => stamp('2026-12-01 13:00:00') }
  end

  def refund_op(number:, amount:, at:)
    { 'number' => number, 'type' => 'refund', 'status' => 'completed', 'amount' => format('%.2f', amount),
      'account_id' => account, 'creation_datetime' => stamp(at) }
  end

  def run(operations, **options)
    described_class.new(client: FakeOperationsClient.new(operations), accounts: accounts, **options).call
  end

  let!(:first) { create(:payment, :prepaid, amount: 900) }
  let!(:second) { create(:payment, :prepaid, amount: 600) }
  let(:payments_ops) do
    [payment_op(number: 'M04047-1', control: first.dotpay_id, amount: 900, at: '2026-11-11 19:01:46'),
     payment_op(number: 'M04059-2', control: second.dotpay_id, amount: 600, at: '2026-11-20 15:55:46')]
  end
  let(:operations) do
    { [account, 'payment'] => payments_ops,
      [account, 'payout'] => [payout_op(number: 'M80031-27900', amount: net_of(1500, 2), at: '2026-11-30 23:59:59')],
      [account, 'refund'] => [] }
  end

  describe 'a payout that reconciles' do
    it 'links the payments of its window to the payout' do
      run(operations)

      expect(first.reload.payout_batch_number).to eq('M80031-27900')
      expect(second.reload.payout_batch_number).to eq('M80031-27900')
    end

    it 'stores the P24 operation number, amount in grosze and payment time on the payment' do
      run(operations)

      expect(first.reload).to have_attributes(p24_transaction_id: 'M04047-1', p24_amount: 90_000,
                                              p24_paid_at: warsaw.parse('2026-11-11 19:01:46'))
    end

    it 'stores the payout with amounts in grosze and the reconciliation result' do
      run(operations)

      payout = Db::P24Payout.find_by!(number: 'M80031-27900')
      expect(payout).to have_attributes(account_id: account, category: 'trainings', amount: 147_915, gross: 150_000,
                                        refunds: 0, payments_count: 2, reconciled: true,
                                        payout_at: warsaw.parse('2026-11-30 23:59:59'))
      expect(payout.commission).to eq(2_085)
      expect(payout.payments).to contain_exactly(first, second)
    end

    it 'returns a summary' do
      summary = run(operations).value!

      expect(summary).to have_attributes(payouts_synced: 1, reconciled: 1, unreconciled: 0, payments_linked: 2, not_in_system: 0)
    end

    it 'is idempotent' do
      run(operations)

      expect { run(operations) }.not_to(change { [Db::P24Payout.count, first.reload.attributes, Db::P24Payout.first.attributes.except('synced_at', 'updated_at')] })
    end

    it 'does not touch updated_at or create versions of the payments' do
      expect { run(operations) }.not_to(change { [first.reload.updated_at, PaperTrail::Version.where(item_type: 'Db::Payment').count] })
    end
  end

  describe 'windows' do
    let(:third) { create(:payment, :prepaid, amount: 100) }
    let(:operations) do
      { [account, 'payment'] => payments_ops + [payment_op(number: 'M05000-3', control: third.dotpay_id, amount: 100, at: '2026-12-05 10:00:00')],
        [account, 'payout'] => [payout_op(number: 'M80031-27900', amount: net_of(1500, 2), at: '2026-11-30 23:59:59'),
                                payout_op(number: 'M80032-00001', amount: net_of(100), at: '2026-12-31 23:59:59')],
        [account, 'refund'] => [] }
    end

    it 'assigns every payment to the payout whose window contains it' do
      run(operations)

      expect(first.reload.payout_batch_number).to eq('M80031-27900')
      expect(third.reload.payout_batch_number).to eq('M80032-00001')
    end

    it 'puts a payment made exactly at the cut-off into that payout, and one a second later into the next' do
      at_cutoff = create(:payment, :prepaid, amount: 50)
      after = create(:payment, :prepaid, amount: 50)
      ops = {
        [account, 'payment'] => [payment_op(number: 'M1-1', control: at_cutoff.dotpay_id, amount: 50, at: '2026-11-30 23:59:59'),
                                 payment_op(number: 'M1-2', control: after.dotpay_id, amount: 50, at: '2026-12-01 00:00:00')],
        [account, 'payout'] => [payout_op(number: 'M-A', amount: net_of(50), at: '2026-11-30 23:59:59'),
                                payout_op(number: 'M-B', amount: net_of(50), at: '2026-12-31 23:59:59')],
        [account, 'refund'] => []
      }

      run(ops)

      expect([at_cutoff.reload.payout_batch_number, after.reload.payout_batch_number]).to eq(%w[M-A M-B])
    end
  end

  describe 'a payout that does not reconcile' do
    let(:operations) do
      { [account, 'payment'] => payments_ops,
        [account, 'payout'] => [payout_op(number: 'M80031-27900', amount: 700.00, at: '2026-11-30 23:59:59')],
        [account, 'refund'] => [] }
    end

    it 'is stored but flagged, and its payments are not linked' do
      summary = run(operations).value!

      expect(Db::P24Payout.find_by!(number: 'M80031-27900')).to have_attributes(reconciled: false, gross: 150_000, amount: 70_000)
      expect(first.reload.payout_batch_number).to be_nil
      expect(summary).to have_attributes(reconciled: 0, unreconciled: 1, payments_linked: 0)
    end

    it 'removes links that an earlier run made when the payout no longer reconciles' do
      first.update_columns(payout_batch_number: 'M80031-27900', p24_transaction_id: 'M04047-1', p24_amount: 90_000)

      run(operations)

      expect(first.reload).to have_attributes(payout_batch_number: nil, p24_transaction_id: nil, p24_amount: nil)
    end
  end

  describe 'a payout with no payments in its window' do
    let(:operations) do
      { [account, 'payment'] => [], [account, 'payout'] => [payout_op(number: 'M-OLD', amount: 71.0, at: '2022-08-01 10:04:34')],
        [account, 'refund'] => [] }
    end

    it 'is stored as not reconciled' do
      run(operations)

      expect(Db::P24Payout.find_by!(number: 'M-OLD')).to have_attributes(reconciled: false, payments_count: 0)
    end
  end

  describe 'refunds' do
    let(:operations) do
      { [account, 'payment'] => payments_ops,
        [account, 'payout'] => [payout_op(number: 'M80031-27900', amount: net_of(1500, 2) - 70, at: '2026-11-30 23:59:59')],
        [account, 'refund'] => [refund_op(number: 'M9-1', amount: 70, at: '2026-11-25 12:00:00')] }
    end

    it 'are taken off the gross sum before comparing with the payout' do
      run(operations)

      expect(Db::P24Payout.find_by!(number: 'M80031-27900')).to have_attributes(refunds: 7_000, reconciled: true)
      expect(first.reload.payout_batch_number).to eq('M80031-27900')
    end
  end

  describe 'small payments with the minimum commission' do
    let(:small) { create(:payment, :prepaid, amount: 15) }
    let(:operations) do
      { [account, 'payment'] => [payment_op(number: 'M-S', control: small.dotpay_id, amount: 15, at: '2026-11-10 10:00:00')],
        [account, 'payout'] => [payout_op(number: 'M-SMALL', amount: 14.70, at: '2026-11-30 23:59:59')],
        [account, 'refund'] => [] }
    end

    it 'reconcile (15.00 PLN is paid out as 14.70)' do
      run(operations)

      expect(Db::P24Payout.find_by!(number: 'M-SMALL').reconciled).to be(true)
    end
  end

  describe 'payments the system does not know' do
    let(:payments_ops) do
      [payment_op(number: 'M04047-1', control: first.dotpay_id, amount: 900, at: '2026-11-11 19:01:46'),
       payment_op(number: 'M-X', control: 'ffffffffffffffffffffffffff', amount: 600, at: '2026-11-20 15:55:46')]
    end

    it 'are counted, and the known ones are still linked' do
      summary = run(operations).value!

      expect(summary).to have_attributes(not_in_system: 1, payments_linked: 1)
      expect(first.reload.payout_batch_number).to eq('M80031-27900')
    end
  end

  describe 'payouts that are not completed' do
    let(:operations) do
      { [account, 'payment'] => payments_ops,
        [account, 'payout'] => [payout_op(number: 'M-PENDING', amount: 1000.0, at: '2026-11-30 23:59:59', status: 'rejected')],
        [account, 'refund'] => [] }
    end

    it 'are ignored' do
      run(operations)

      expect(Db::P24Payout.count).to eq(0)
    end
  end

  describe 'payouts with status processing' do
    # In April and May 2024 three accounts had payouts that stayed "processing" in the API although the money was
    # transferred. They still close a window, otherwise their payments merge into the next payout.
    let(:april) { create(:payment, :prepaid, amount: 100) }
    let(:june) { create(:payment, :prepaid, amount: 200) }
    let(:operations) do
      { [account, 'payment'] => [payment_op(number: 'M-A', control: april.dotpay_id, amount: 100, at: '2024-04-10 10:00:00'),
                                 payment_op(number: 'M-J', control: june.dotpay_id, amount: 200, at: '2024-06-10 10:00:00')],
        [account, 'payout'] => [payout_op(number: 'M-APR', amount: net_of(100), at: '2024-04-30 23:59:59', status: 'processing'),
                                payout_op(number: 'M-JUN', amount: net_of(200), at: '2024-06-30 23:59:59')],
        [account, 'refund'] => [] }
    end

    it 'are synced and keep the payments of the next payout apart' do
      run(operations)

      expect([april.reload.payout_batch_number, june.reload.payout_batch_number]).to eq(%w[M-APR M-JUN])
      expect(Db::P24Payout.where(reconciled: true).count).to eq(2)
    end
  end

  describe 'incremental runs' do
    # 450 old payments (5 pages), three payouts already stored, one new payout with 3 new payments.
    let(:old_ops) do
      Array.new(450) { |i| payment_op(number: "M-OLD-#{i}", control: "old#{i}".ljust(26, '0'), amount: 10, at: '2026-01-15 10:00:00') }
    end
    let(:new_payments) { Array.new(3) { create(:payment, :prepaid, amount: 100) } }
    let(:new_ops) do
      new_payments.each_with_index.map { |p, i| payment_op(number: "M-NEW-#{i}", control: p.dotpay_id, amount: 100, at: '2026-11-15 10:00:00') }
    end
    let(:payouts) do
      [payout_op(number: 'M-P1', amount: 1, at: '2026-01-31 23:59:59'), payout_op(number: 'M-P2', amount: 1, at: '2026-02-28 23:59:59'),
       payout_op(number: 'M-P3', amount: 1, at: '2026-03-31 23:59:59'),
       payout_op(number: 'M-P4', amount: net_of(300, 3), at: '2026-11-30 23:59:59')]
    end
    let(:operations) { { [account, 'payment'] => old_ops + new_ops, [account, 'payout'] => payouts, [account, 'refund'] => [] } }
    let(:client) { FakeOperationsClient.new(operations) }

    before do
      %w[M-P1 M-P2 M-P3].each_with_index do |number, i|
        Db::P24Payout.create!(number: number, account_id: account, category: 'trainings', amount: 1, payout_at: warsaw.parse("2026-0#{i + 1}-28 23:59:59"), reconciled: true)
      end
    end

    it 'reads only the last pages of payments, not the whole history' do
      described_class.new(client: client, accounts: accounts).call

      payment_pages = client.requests.select { |_, type, _| type == 'payment' }.map(&:last)
      expect(payment_pages.size).to be < 5
      expect(new_payments.map { |p| p.reload.payout_batch_number }).to all(eq('M-P4'))
    end

    it 'with full: true re-evaluates every payout and reads the whole history' do
      described_class.new(client: client, accounts: accounts, full: true).call

      payment_pages = client.requests.select { |_, type, _| type == 'payment' }.map(&:last)
      expect(payment_pages.uniq.size).to eq(5)
      expect(Db::P24Payout.where(number: %w[M-P1 M-P2 M-P3 M-P4]).pluck(:synced_at)).to all(be_present)
    end
  end

  describe 'since:' do
    let(:old) { create(:payment, :prepaid, amount: 100) }
    let(:recent) { create(:payment, :prepaid, amount: 200) }
    let(:operations) do
      { [account, 'payment'] => [payment_op(number: 'M-O', control: old.dotpay_id, amount: 100, at: '2026-10-10 10:00:00'),
                                 payment_op(number: 'M-R', control: recent.dotpay_id, amount: 200, at: '2026-11-10 10:00:00')],
        [account, 'payout'] => [payout_op(number: 'M-OCT', amount: net_of(100), at: '2026-10-31 23:59:59'),
                                payout_op(number: 'M-NOV', amount: net_of(200), at: '2026-11-30 23:59:59')],
        [account, 'refund'] => [] }
    end

    it 'only syncs payouts cut off from that time on, with the right window' do
      described_class.new(client: FakeOperationsClient.new(operations), accounts: accounts, since: warsaw.parse('2026-11-01')).call

      expect(Db::P24Payout.pluck(:number)).to eq(['M-NOV'])
      expect(recent.reload.payout_batch_number).to eq('M-NOV')
      expect(old.reload.payout_batch_number).to be_nil
    end
  end

  describe 'when the API fails' do
    it 'returns a Failure and keeps what was saved before' do
      Db::P24Payout.create!(number: 'M-KEEP', account_id: account, amount: 1, payout_at: Time.current, reconciled: true)

      result = described_class.new(client: FakeOperationsClient.new({}, failure: [:request_failed, 'HTTP 500']), accounts: accounts).call

      expect(result).to be_failure
      expect(result.failure).to eq([:request_failed, 'HTTP 500'])
      expect(Db::P24Payout.where(number: 'M-KEEP')).to exist
    end
  end

  describe 'accounts' do
    let(:secrets_class) do
      Struct.new(:dotpay_fees_id, :dotpay_trainings_id, :dotpay_donations_id, :dotpay_reservations_id,
                 :dotpay_donations_other_id, :dotpay_club_trips_id)
    end

    it 'defaults to the six Dotpay accounts of the configuration' do
      secrets = secrets_class.new('1', '2', '3', '4', '5', '6')

      expect(described_class.default_accounts(secrets)).to eq(fees: '1', trainings: '2', donations: '3', reservations: '4',
                                                              donations_other: '5', club_trips: '6')
    end

    it 'skips an account without an id' do
      secrets = secrets_class.new('1', nil, '', nil, nil, nil)

      expect(described_class.default_accounts(secrets)).to eq(fees: '1')
    end
  end
end
