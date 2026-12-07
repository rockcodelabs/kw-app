# frozen_string_literal: true

module Payments
  module Operation
    # Imports the "Lista transakcji" export of the Przelewy24 panel (tab separated) and stores, for every transaction
    # we can match by "ID sesji" (= Db::Payment#dotpay_id), the payout batch ("Nr paczki") it was paid out in.
    #
    # Safe to repeat: the same file twice gives the same result. Payments are updated with update_columns, so
    # updated_at and PaperTrail versions stay untouched (this is reporting data, not a change of the payment).
    class ImportPayouts
      include Dry::Monads[:result, :do]

      Summary = Struct.new(:matched, :pending, :skipped, :unmatched, :amount_mismatches, :batches, keyword_init: true)

      COLUMNS = {
        session_id: 'ID sesji',
        batch: 'Nr paczki',
        amount: 'Kwota',
        transaction_id: 'ID transakcji',
        paid_at: 'Data wpłaty',
        result: 'Wynik transakcji'
      }.freeze
      REQUIRED = %i[session_id batch amount].freeze
      COMPLETED_RESULT = 'wykonana'
      TIME_ZONE = ActiveSupport::TimeZone['Europe/Warsaw']
      INVALID_FILE = 'To nie jest eksport transakcji z panelu Przelewy24 (brak kolumn "ID sesji", "Nr paczki" i "Kwota").'

      def call(content)
        text = yield decode(content)
        rows = yield parse(text)

        Success(import(rows))
      end

      private

      def decode(content)
        return Failure([:invalid_file, 'Plik jest pusty.']) if content.blank?

        bytes = content.to_s
        text = bytes.dup.force_encoding(Encoding::UTF_8)
        unless text.valid_encoding?
          text = bytes.dup.force_encoding('Windows-1250').encode('UTF-8', invalid: :replace, undef: :replace)
        end
        Success(text.delete_prefix("\uFEFF"))
      end

      def parse(text)
        lines = text.lines.map(&:chomp)
        header_index = lines.index { |line| line.include?(COLUMNS[:session_id]) && line.include?(COLUMNS[:batch]) }
        return Failure([:invalid_file, INVALID_FILE]) unless header_index

        delimiter = lines[header_index].include?("\t") ? "\t" : ';'
        names = lines[header_index].split(delimiter, -1).map(&:strip)
        positions = COLUMNS.transform_values { |name| names.index(name) }
        return Failure([:invalid_file, INVALID_FILE]) if REQUIRED.any? { |key| positions[key].nil? }

        rows = lines.drop(header_index + 1).reject { |line| line.strip.empty? }.map do |line|
          fields = line.split(delimiter, -1)
          positions.transform_values { |position| position && fields[position]&.strip }
        end
        Success(rows)
      end

      def import(rows)
        summary = Summary.new(matched: 0, pending: 0, skipped: 0, unmatched: [], amount_mismatches: [], batches: [])
        candidates = collect_candidates(rows, summary)
        payments = Db::Payment.where(dotpay_id: candidates.map { |row| row[:session_id] }).index_by(&:dotpay_id)

        Db::Payment.transaction do
          candidates.each { |row| assign(row, payments[row[:session_id]], summary) }
        end
        summary.batches.uniq!
        summary
      end

      def collect_candidates(rows, summary)
        rows.each_with_object([]) do |row, candidates|
          if row[:session_id].blank? || not_completed?(row)
            summary.skipped += 1
          elsif row[:batch].blank?
            summary.pending += 1
          else
            candidates << row
          end
        end
      end

      def not_completed?(row)
        row[:result].present? && row[:result].casecmp(COMPLETED_RESULT) != 0
      end

      def assign(row, payment, summary)
        amount = Integer(row[:amount].to_s, exception: false)
        return summary.unmatched << unmatched_entry(row, amount) unless payment

        payment.update_columns(
          payout_batch_number: row[:batch],
          p24_transaction_id: row[:transaction_id].presence,
          p24_amount: amount,
          p24_paid_at: parse_time(row[:paid_at])
        )
        summary.matched += 1
        summary.batches << row[:batch]
        expected = payment.amount && payment.amount * 100
        return unless expected && amount && expected != amount

        summary.amount_mismatches << { session_id: row[:session_id], transaction_id: row[:transaction_id],
                                       expected: expected, actual: amount }
      end

      def unmatched_entry(row, amount)
        { session_id: row[:session_id], transaction_id: row[:transaction_id], amount: amount, batch: row[:batch] }
      end

      def parse_time(value)
        value.present? ? TIME_ZONE.parse(value) : nil
      rescue ArgumentError
        nil
      end
    end
  end
end
