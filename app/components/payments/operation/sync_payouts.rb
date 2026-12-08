# frozen_string_literal: true

module Payments
  module Operation
    # Reads payouts, payments and refunds of the six Przelewy24 accounts from the legacy Dotpay API (read-only) and
    # links every payment to the payout that paid it out.
    #
    # The API has no list of the payments inside a payout. P24 pays out everything that was paid since the previous
    # payout, so a payment belongs to the payout whose window (previous cut-off, this cut-off] contains it. That is an
    # inference, so every payout is reconciled: payments minus refunds minus commission has to match the amount
    # transferred. Only a payout that reconciles gets payments linked (payments.payout_batch_number = payout number);
    # others are stored with reconciled: false and nothing linked.
    #
    # Checked against production on 2026-12-08: 187 of 219 payouts reconcile; the rest are the first 2022 payouts
    # (before the API history) and irregular payouts of the 2023 migration. Commission is 1.39% with a minimum per
    # payment, so the tolerance is generous but still catches a window that is off.
    #
    # Incremental: new payouts and the last RECHECK_LAST ones are (re)processed (all of them with full: true, for a
    # backfill or after a rule change; `since:` limits any of this to payouts cut off at or after that time), and
    # payments are read from the last
    # pages backwards (the list is oldest first, 100 per page).
    class SyncPayouts
      include Dry::Monads[:result, :do]

      Summary = Struct.new(:payouts_synced, :reconciled, :unreconciled, :payments_linked, :not_in_system, :by_category,
                           keyword_init: true)

      CATEGORY_SECRETS = {
        fees: :dotpay_fees_id, trainings: :dotpay_trainings_id, donations: :dotpay_donations_id,
        reservations: :dotpay_reservations_id, donations_other: :dotpay_donations_other_id,
        club_trips: :dotpay_club_trips_id
      }.freeze
      TIME_ZONE = ActiveSupport::TimeZone['Europe/Warsaw']
      PAGE_SIZE = Payments::Dotpay::OperationsClient::PAGE_SIZE
      RECHECK_LAST = 2
      PAYOUT_STATUSES = %w[completed processing].freeze # "processing" stayed on some 2024 payouts that were paid out
      COMMISSION_FLOOR = 0.005 # of the gross sum
      COMMISSION_CEILING = 0.017
      MINIMUM_COMMISSION_PER_PAYMENT = 35 # grosze, upper bound of the minimum fee per payment

      def self.default_accounts(secrets = Rails.application.secrets)
        CATEGORY_SECRETS.transform_values { |name| secrets.public_send(name).to_s }.reject { |_, id| id.blank? }
      end

      def initialize(client: Payments::Dotpay::OperationsClient.new, accounts: self.class.default_accounts, full: false, since: nil)
        @client = client
        @accounts = accounts
        @full = full
        @since = since
      end

      def call
        summary = Summary.new(payouts_synced: 0, reconciled: 0, unreconciled: 0, payments_linked: 0, not_in_system: 0,
                              by_category: {})
        @accounts.each { |category, account_id| yield sync_account(category.to_s, account_id.to_s, summary) }
        Success(summary)
      end

      private

      def sync_account(category, account_id, summary)
        payouts = yield fetch_all(account_id, 'payout')
        payouts = payouts.select { |op| PAYOUT_STATUSES.include?(op['status']) }.sort_by { |op| at(op) }
        targets = targets_for(account_id, payouts)
        return Success(nil) if targets.empty?

        refunds = yield fetch_all(account_id, 'refund')
        payments = yield fetch_payments(account_id, window_start(payouts, targets.first))
        targets.each do |payout_op|
          sync_payout(category, account_id, payout_op, previous_cutoff(payouts, payout_op), payments, refunds, summary)
        end
        Success(nil)
      end

      def targets_for(account_id, payouts)
        targets = @full ? payouts : unseen_or_recent(account_id, payouts)
        @since ? targets.select { |op| at(op) >= @since } : targets
      end

      def unseen_or_recent(account_id, payouts)
        known = Db::P24Payout.where(account_id: account_id).pluck(:number)
        payouts.select.with_index { |op, i| known.exclude?(op['number']) || i >= payouts.size - RECHECK_LAST }
      end

      def previous_cutoff(payouts, payout_op)
        index = payouts.index { |op| op['number'] == payout_op['number'] }
        index.positive? ? at(payouts[index - 1]) : nil
      end

      def window_start(payouts, first_target)
        previous_cutoff(payouts, first_target)
      end

      def sync_payout(category, account_id, payout_op, from, payments, refunds, summary)
        to = at(payout_op)
        window = payments.select { |op| (from.nil? || at(op) > from) && at(op) <= to }
        gross = window.sum { |op| grosze(op['amount']) }
        refunded = refunds.select { |op| (from.nil? || at(op) > from) && at(op) <= to }.sum { |op| grosze(op['amount']).abs }
        net = grosze(payout_op['amount'])
        reconciled = reconciled?(gross: gross, refunds: refunded, net: net, count: window.size)

        Db::P24Payout.transaction do
          save_payout(category, account_id, payout_op, window.size, gross, refunded, net, reconciled)
          linked = reconciled ? link_payments(payout_op['number'], window, summary) : 0
          unlink_others(payout_op['number'], reconciled ? window : [])
          summary.payments_linked += linked
        end
        count_payout(summary, category, reconciled)
      end

      def reconciled?(gross:, refunds:, net:, count:)
        return false if count.zero? || gross <= 0

        commission = gross - refunds - net
        floor = (gross * COMMISSION_FLOOR).floor
        ceiling = [(gross * COMMISSION_CEILING).ceil, MINIMUM_COMMISSION_PER_PAYMENT * count].max
        commission.between?(floor, ceiling)
      end

      def save_payout(category, account_id, payout_op, count, gross, refunded, net, reconciled)
        payout = Db::P24Payout.find_or_initialize_by(number: payout_op['number'])
        payout.update!(account_id: account_id, category: category, amount: net, gross: gross, refunds: refunded,
                       payments_count: count, payout_at: at(payout_op), executed_at: parse(payout_op['status_datetime']),
                       reconciled: reconciled, synced_at: Time.current)
      end

      def link_payments(number, window, summary)
        by_control = Db::Payment.where(dotpay_id: window.map { |op| op['control'] }.compact).index_by(&:dotpay_id)
        window.count do |op|
          payment = by_control[op['control']]
          unless payment
            summary.not_in_system += 1
            next false
          end

          attributes = { payout_batch_number: number, p24_transaction_id: op['number'], p24_amount: grosze(op['amount']),
                         p24_paid_at: at(op) }
          payment.update_columns(attributes) unless payment.attributes.symbolize_keys.slice(*attributes.keys) == attributes
          true
        end
      end

      def unlink_others(number, window)
        keep = window.map { |op| op['control'] }.compact
        Db::Payment.where(payout_batch_number: number).where.not(dotpay_id: keep)
                   .update_all(payout_batch_number: nil, p24_transaction_id: nil, p24_amount: nil, p24_paid_at: nil)
      end

      def count_payout(summary, category, reconciled)
        summary.payouts_synced += 1
        reconciled ? summary.reconciled += 1 : summary.unreconciled += 1
        counts = (summary.by_category[category] ||= { reconciled: 0, unreconciled: 0 })
        counts[reconciled ? :reconciled : :unreconciled] += 1
      end

      # All operations of one type (payouts and refunds are short lists).
      def fetch_all(account_id, type, status: nil)
        first = yield @client.page(account_id: account_id, type: type, status: status, page: 1)
        results = first[:results].dup
        (2..pages(first[:count])).each do |number|
          results.concat(yield(@client.page(account_id: account_id, type: type, status: status, page: number))[:results])
        end
        Success(results)
      end

      # Completed payments from the last pages backwards until a page reaches back to `since` (all when nil).
      def fetch_payments(account_id, since)
        first = yield @client.page(account_id: account_id, type: 'payment', status: 'completed', page: 1)
        last_page = pages(first[:count])
        results = []
        last_page.downto(1) do |number|
          page = number == 1 ? first : yield(@client.page(account_id: account_id, type: 'payment', status: 'completed', page: number))
          results.concat(page[:results])
          break if since && page[:results].any? { |op| at(op) <= since }
        end
        Success(results)
      end

      def pages(count)
        [(count.to_f / PAGE_SIZE).ceil, 1].max
      end

      def at(operation)
        parse(operation['creation_datetime'])
      end

      def parse(text)
        text.present? ? TIME_ZONE.parse(text) : nil
      end

      def grosze(amount)
        (BigDecimal(amount.to_s) * 100).round.to_i
      end
    end
  end
end
