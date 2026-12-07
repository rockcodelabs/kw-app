# frozen_string_literal: true

module Payments
  module Admin
    # Admin > Wypłaty P24: which Przelewy24 payout batch ("paczka") contains which payments.
    # Data comes from importing the panel export of transactions (Payments::Operation::ImportPayouts).
    class PayoutsController < ::Admin::BaseController
      append_view_path 'app/components'

      MAX_FILE_SIZE = 10.megabytes
      TIME_ZONE = 'Europe/Warsaw'
      PAYABLE_LABELS = {
        'Db::Membership::Fee' => 'Składka',
        'Training::Supplementary::SignUpRecord' => 'Zapis na wydarzenie',
        'Events::Db::SignUpRecord' => 'Zapis na zawody',
        'Business::SignUpRecord' => 'Kurs Szkoły Alpinizmu',
        'Db::Reservation' => 'Rezerwacja sprzętu',
        'Charity::DonationRecord' => 'Darowizna',
        'Db::Mas::SignUp' => 'MAS',
        'Db::Profile' => 'Profil',
        'Shop::OrderRecord' => 'Sklepik'
      }.freeze

      before_action :require_admin

      helper_method :zloty, :paid_at_label, :payable_label, :payable_description

      def index
        load_batches
      end

      def show
        @batch_number = params[:id]
        @payments = Db::Payment.in_payout_batch.where(payout_batch_number: @batch_number)
                               .includes(:payable).order(:p24_paid_at, :id).to_a
        return redirect_to(admin_payouts_path, alert: 'Nie ma takiej paczki.') if @payments.empty?

        @gross = @payments.sum { |payment| payment.p24_amount.to_i }
      end

      def create
        file = params[:file]
        unless file.respond_to?(:read)
          return redirect_to(admin_payouts_path, alert: 'Wybierz plik z listą transakcji z panelu Przelewy24.')
        end
        if file.size > MAX_FILE_SIZE
          return redirect_to(admin_payouts_path, alert: 'Plik jest za duży (maksymalnie 10 MB).')
        end

        result = Payments::Operation::ImportPayouts.new.call(file.read)
        load_batches
        if result.success?
          @import_result = result.value!
          render :index
        else
          @import_error = result.failure.last
          render :index, status: :unprocessable_entity
        end
      end

      private

      def require_admin
        return if user_signed_in? && current_user.admin?

        redirect_to root_url, alert: 'Nie masz dostępu!'
      end

      def load_batches
        @batches = Db::Payment.in_payout_batch.group(:payout_batch_number)
                              .order(Arel.sql('MAX(p24_paid_at) DESC NULLS LAST'))
                              .pluck(:payout_batch_number, Arel.sql('COUNT(*)'), Arel.sql('SUM(p24_amount)'),
                                     Arel.sql('MIN(p24_paid_at)'), Arel.sql('MAX(p24_paid_at)'))
      end

      def zloty(grosze)
        return '—' if grosze.nil?

        "#{helpers.number_with_precision(grosze.to_i / 100.0, precision: 2, delimiter: ' ', separator: ',')} zł"
      end

      def paid_at_label(time)
        time&.in_time_zone(TIME_ZONE)&.strftime('%Y-%m-%d %H:%M') || '—'
      end

      def payable_label(payment)
        PAYABLE_LABELS.fetch(payment.payable_type, payment.payable_type.presence || 'Brak powiązania')
      end

      def payable_description(payment)
        return '(usunięty zapis)' if payment.payable_type.present? && payment.payable.nil?

        payment.payable.try(:description).presence
      end
    end
  end
end
