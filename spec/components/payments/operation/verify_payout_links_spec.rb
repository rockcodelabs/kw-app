# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Payments::Operation::VerifyPayoutLinks do
  subject(:report) { described_class.new.call.value! }

  def payout(number, category, at, reconciled: true)
    Db::P24Payout.create!(number: number, account_id: category, category: category, amount: 1, payout_at: at, reconciled: reconciled)
  end

  it 'counts online-paid payments, ignoring cash, unpaid and deleted ones' do
    create(:payment, :prepaid)
    create(:payment, :prepaid, :cash)
    create(:payment, :unpaid)
    create(:payment, :prepaid, deleted: true)

    expect(report.online_paid).to eq(1)
  end

  it 'reports linked and unlinked-but-due payments around the cut-off' do
    payout('M-1', 'fees', Time.zone.parse('2026-11-30 23:59:59'))
    payout('M-2', 'trainings', Time.zone.parse('2026-10-31 23:59:59'))
    linked = create(:payment, :prepaid, payout_batch_number: 'M-1', updated_at: '2026-11-10')
    orphan = create(:payment, :prepaid, updated_at: '2026-09-10')
    recent = create(:payment, :prepaid, updated_at: '2026-11-20')

    expect(report).to have_attributes(linked: 1, unlinked_due: 1, not_yet_due: 1, due_cutoff: Time.zone.parse('2026-10-31 23:59:59'))
    expect(report.unlinked_due_by_year).to eq(2026 => 1)
    expect([linked, orphan, recent].map(&:id).size).to eq(3)
  end

  it 'ignores payments from before the API history and accounts without a recent payout' do
    payout('M-1', 'fees', Time.zone.parse('2026-11-30 23:59:59'))
    payout('M-OLD', 'donations_other', Time.zone.parse('2023-04-30 23:59:59'))
    create(:payment, :prepaid, updated_at: '2019-05-01')
    due = create(:payment, :prepaid, updated_at: '2026-11-10')

    expect(report).to have_attributes(due_cutoff: Time.zone.parse('2026-11-30 23:59:59'), unlinked_due: 1, before_history: 1, not_yet_due: 0)
    expect(report.unlinked_due_by_year).to eq(2026 => 1)
    expect(due).to be_persisted
  end

  it 'has no due payments when there is no reconciled payout yet' do
    payout('M-1', 'fees', Time.zone.parse('2026-11-30 23:59:59'), reconciled: false)
    create(:payment, :prepaid, updated_at: '2020-01-01')

    expect(report).to have_attributes(due_cutoff: nil, unlinked_due: 0, unreconciled_payouts: 1)
  end

  it 'flags links to a payout that is not stored' do
    create(:payment, :prepaid, payout_batch_number: 'M-GONE')

    expect(report.dangling_links).to eq(1)
    expect(report.ok?).to be(false)
  end

  it 'is ok when every link has its payout' do
    payout('M-1', 'fees', Time.zone.parse('2026-11-30 23:59:59'))
    create(:payment, :prepaid, payout_batch_number: 'M-1')

    expect(report.ok?).to be(true)
  end
end
