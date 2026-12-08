# frozen_string_literal: true

module Payments
  module Operation
    # Read-only check (database only, no API call) that online-paid payments are connected to a payout.
    #
    # A payment is "due" when it was paid after the API history starts (2022-08-03, the first payment the API
    # returns) and before the cut-off of the oldest of the active categories' newest reconciled payouts: from then on
    # P24 has certainly paid it out somewhere, so it should be linked. The cut-off is conservative on purpose (the
    # minimum over the categories, because payments do not store their account); a category without a payout in the
    # last 13 months (donations_other) is dormant and does not hold it back. The payment time is approximated by
    # updated_at (set when the payment was charged).
    #
    # Also reports integrity problems: payments pointing at a payout number that is not in p24_payouts.
    class VerifyPayoutLinks
      include Dry::Monads[:result]

      HISTORY_START = Time.utc(2022, 8, 3)
      DORMANT_AFTER = 13.months

      Report = Struct.new(:online_paid, :linked, :due_cutoff, :unlinked_due, :unlinked_due_by_year, :not_yet_due,
                          :before_history, :dangling_links, :payouts, :unreconciled_payouts, keyword_init: true) do
        def ok?
          dangling_links.zero?
        end
      end

      def call
        online = Db::Payment.where(state: 'prepaid', cash: false, deleted: false)
        linked = online.in_payout_batch
        cutoff = due_cutoff
        unlinked = online.where(payout_batch_number: nil)
        due = cutoff ? unlinked.where(payments: { updated_at: HISTORY_START..cutoff }) : unlinked.none

        Success(Report.new(
          online_paid: online.count, linked: linked.count, due_cutoff: cutoff, unlinked_due: due.count,
          unlinked_due_by_year: due.group("date_part('year', payments.updated_at)::int").count.sort.to_h,
          not_yet_due: cutoff ? unlinked.where('payments.updated_at > ?', cutoff).count : unlinked.where('payments.updated_at >= ?', HISTORY_START).count,
          before_history: unlinked.where('payments.updated_at < ?', HISTORY_START).count,
          dangling_links: Db::Payment.in_payout_batch.where.not(payout_batch_number: Db::P24Payout.select(:number)).count,
          payouts: Db::P24Payout.count, unreconciled_payouts: Db::P24Payout.where(reconciled: false).count
        ))
      end

      private

      def due_cutoff
        newest = Db::P24Payout.group(:category).maximum(:payout_at)
        return nil if newest.empty?

        active = newest.select { |_, at| at >= newest.values.max - DORMANT_AFTER }.keys
        Db::P24Payout.where(reconciled: true, category: active).group(:category).maximum(:payout_at).values.min
      end
    end
  end
end
