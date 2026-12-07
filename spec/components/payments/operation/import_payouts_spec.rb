# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Payments::Operation::ImportPayouts do
  subject(:operation) { described_class.new }

  let!(:payment) { create(:payment, :prepaid, amount: 900) }
  let!(:other_payment) { create(:payment, :prepaid, amount: 600) }

  describe '#call' do
    context 'with an export that matches our payments' do
      let(:content) do
        p24_export([
          { session_id: payment.dotpay_id, amount: 90_000, transaction_id: 'M04047-49262', paid_at: '2026-11-11 19:03' },
          { session_id: other_payment.dotpay_id, amount: 60_000, transaction_id: 'M04059-03548', paid_at: '2026-11-20 15:56' }
        ])
      end

      it 'returns Success with the number of matched payments' do
        result = operation.call(content)

        expect(result).to be_success
        expect(result.value!.matched).to eq(2)
      end

      it 'stores batch, P24 transaction id, amount in grosze and payment time' do
        operation.call(content)

        payment.reload
        expect(payment.payout_batch_number).to eq('35337844')
        expect(payment.p24_transaction_id).to eq('M04047-49262')
        expect(payment.p24_amount).to eq(90_000)
        expect(payment.p24_paid_at).to eq(ActiveSupport::TimeZone['Europe/Warsaw'].parse('2026-11-11 19:03'))
      end

      it 'is idempotent when the same file is imported twice' do
        operation.call(content)

        expect { operation.call(content) }.not_to(change { payment.reload.attributes })
      end

      it 'does not touch updated_at or create versions' do
        expect { operation.call(content) }.not_to(change { [payment.reload.updated_at, PaperTrail::Version.count] })
      end

      it 'reports no unmatched rows and no mismatches' do
        value = operation.call(content).value!

        expect(value.unmatched).to be_empty
        expect(value.amount_mismatches).to be_empty
      end
    end

    context 'with a session id that is not in our database' do
      let(:content) { p24_export([{ session_id: 'ffffffffffffffffffffffffff', amount: 1_000, transaction_id: 'M1-1' }]) }

      it 'still succeeds and lists the row as unmatched' do
        value = operation.call(content).value!

        expect(value.matched).to eq(0)
        expect(value.unmatched).to contain_exactly(
          a_hash_including(session_id: 'ffffffffffffffffffffffffff', transaction_id: 'M1-1', amount: 1_000)
        )
      end
    end

    context 'with a row that has no batch number yet (not paid out)' do
      let(:content) { p24_export([{ session_id: payment.dotpay_id, batch: '' }]) }

      it 'leaves the payment untouched and counts the row as pending' do
        value = operation.call(content).value!

        expect(value.pending).to eq(1)
        expect(value.matched).to eq(0)
        expect(payment.reload.payout_batch_number).to be_nil
      end
    end

    context 'with a row whose result is not "wykonana"' do
      let(:content) { p24_export([{ session_id: payment.dotpay_id, result: 'zwrot' }]) }

      it 'skips the row' do
        value = operation.call(content).value!

        expect(value.skipped).to eq(1)
        expect(payment.reload.payout_batch_number).to be_nil
      end
    end

    context 'when the P24 amount differs from our payment amount' do
      let(:content) { p24_export([{ session_id: payment.dotpay_id, amount: 50_000 }]) }

      it 'imports the row and reports the mismatch' do
        value = operation.call(content).value!

        expect(payment.reload.payout_batch_number).to eq('35337844')
        expect(value.amount_mismatches).to contain_exactly(
          a_hash_including(session_id: payment.dotpay_id, expected: 90_000, actual: 50_000)
        )
      end
    end

    context 'when a payment was already assigned to another batch' do
      before { payment.update_columns(payout_batch_number: '1') }

      it 'overwrites it with the batch from P24' do
        operation.call(p24_export([{ session_id: payment.dotpay_id }]))

        expect(payment.reload.payout_batch_number).to eq('35337844')
      end
    end

    context 'with Windows line endings and a byte order mark' do
      let(:content) { "\uFEFF" + p24_export([{ session_id: payment.dotpay_id }], line_break: "\r\n") }

      it 'parses the file' do
        expect(operation.call(content).value!.matched).to eq(1)
      end
    end

    context 'with a file saved in Windows-1250' do
      let(:content) do
        p24_export([{ session_id: payment.dotpay_id, title: 'Opłata od Łukasz Żółć' }])
          .encode('Windows-1250').force_encoding('BINARY')
      end

      it 'parses the file' do
        expect(operation.call(content).value!.matched).to eq(1)
      end
    end

    context 'with a file that is not a P24 export' do
      it 'fails for an empty file' do
        expect(operation.call('')).to be_failure
      end

      it 'fails when the required columns are missing' do
        result = operation.call("a\tb\tc\n1\t2\t3\n")

        expect(result).to be_failure
        expect(result.failure.first).to eq(:invalid_file)
      end

      it 'fails for nil' do
        expect(operation.call(nil)).to be_failure
      end
    end
  end
end
