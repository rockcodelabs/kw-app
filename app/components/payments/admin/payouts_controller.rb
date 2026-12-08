# frozen_string_literal: true

module Payments
  module Admin
    # Admin > Wypłaty P24: payouts from Przelewy24 to the club's bank account and the payments each one paid out.
    # Data is synced daily from the P24 API (Payments::Operation::SyncPayouts); nothing is edited here.
    class PayoutsController < ::Admin::BaseController
      append_view_path 'app/components'

      TIME_ZONE = 'Europe/Warsaw'
      CATEGORY_LABELS = {
        'fees' => 'Klub (składki)', 'trainings' => 'Szkolenia', 'donations' => 'Darowizny', 'reservations' => 'Wypożyczalnia',
        'donations_other' => 'Darowizna na rzecz KW', 'club_trips' => 'Wyjazdy klubowe'
      }.freeze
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

      helper_method :zloty, :stamp, :category_label, :payable_label, :payable_description

      def index
        @category = params[:category].presence_in(CATEGORY_LABELS.keys)
        @payouts = Db::P24Payout.newest_first
        @payouts = @payouts.where(category: @category) if @category
        @payouts = @payouts.to_a
        @last_synced_at = Db::P24Payout.maximum(:synced_at)
        @verification = Payments::Operation::VerifyPayoutLinks.new.call.value!
      end

      def show
        @payout = Db::P24Payout.find_by(number: params[:id])
        return redirect_to(admin_payouts_path, alert: 'Nie ma takiej wypłaty.') unless @payout

        @payments = @payout.payments.includes(:payable).order(:p24_paid_at, :id).to_a
      end

      private

      def require_admin
        return if user_signed_in? && current_user.admin?

        redirect_to root_url, alert: 'Nie masz dostępu!'
      end

      def zloty(grosze)
        return '—' if grosze.nil?

        "#{helpers.number_with_precision(grosze.to_i / 100.0, precision: 2, delimiter: ' ', separator: ',')} zł"
      end

      def stamp(time)
        time&.in_time_zone(TIME_ZONE)&.strftime('%Y-%m-%d %H:%M') || '—'
      end

      def category_label(category)
        CATEGORY_LABELS.fetch(category.to_s, category.to_s.presence || '—')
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
