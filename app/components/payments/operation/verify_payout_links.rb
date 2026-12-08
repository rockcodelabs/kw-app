# frozen_string_literal: true

module Payments
  module Operation
    # Read-only check (database only, no API call) that online-paid payments are connected to a payout.
    #
    # A payment is "due" when it was paid before the cut-off of the oldest of the categories' newest reconciled
    # payouts: from then on P24 has certainly paid it out somewhere, so it should be linked. The cut-off is
    # conservative on purpose (it is the minimum over the categories, because payments do not store their account).
    # The payment time is approximated by updated_at (set when the payment was charged).
    #
    # Also reports integrity problems: payments pointing at a payout number that is not in p24_payouts.
    class VerifyPayoutLinks
      include Dry::Monads[:result]

      Report = Struct.new(:online_paid, :linked, :due_cutoff, :unlinked_due, :unlinked_due_by_year, :not_yet_due,
                          :dangling_links, :payouts, :unreconciled_payouts, keyword_init: true) do
        def ok?
          dangling_links.zero?
        end
      end

      def call
        online = Db::Payment.where(state: 'prepaid', cash: false, deleted: false)
        linked = online.in_payout_batch
        cutoff = due_cutoff
        unlinked = online.where(payout_batch_number: nil)
        due = cutoff ? unlinked.where('payments.updated_at <= ?', cutoff) : unlinked.none

        Success(Report.new(
          online_paid: online.count, linked: linked.count, due_cutoff: cutoff, unlinked_due: due.count,
          unlinked_due_by_year: due.group("date_part('year', payments.updated_at)::int").count.sort.to_h,
          not_yet_due: unlinked.count - due.count,
          dangling_links: Db::Payment.in_payout_batch.where.not(payout_batch_number: Db::P24Payout.select(:number)).count,
          payouts: Db::P24Payout.count, unreconciled_payouts: Db::P24Payout.where(reconciled: false).count
        ))
      end

      private

      def due_cutoff
        Db::P24Payout.where(reconciled: true).group(:category).maximum(:payout_at).values.min
      end
    end
  end
end
