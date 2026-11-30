# frozen_string_literal: true

class PaymentsController < ApplicationController
  def index
  end

  def destroy

  end

  def refund
    unless user_signed_in? && (current_user.admin? || current_user.roles.include?('events'))
      return redirect_back(fallback_location: root_path, alert: 'Nie masz uprawnień')
    end

    payment = Db::Payment.find(params[:id])

    result = Payments::Dotpay::GetOperationRequest.new(code: payment.dotpay_id).execute
    result.success do |response|
      if JSON.parse(response)["results"].any?
        res = Payments::Dotpay::RefundPaymentRequest.new(code: JSON.parse(response)["results"][0]["number"]).execute
        res.success do
          payment.update(refunded_at: Time.current)
          return redirect_back(fallback_location: root_path, notice: 'Zwrócono')
        end
        res.dotpay_request_error do
          return redirect_back(fallback_location: root_path, alert: 'Błąd podczas zwrotu!')
        end
      else
        return redirect_back(fallback_location: root_path, alert: 'Brak płatności do zwrotu!')
      end
    end
    result.dotpay_request_error do
      return redirect_back(fallback_location: root_path, alert: 'Błąd podczas zwrotu!')
    end
  end

  def mark_as_paid
    payment = Db::Payment.find(params[:id])
    if user_signed_in? && (current_user.admin? || current_user.roles.include?('events'))
      payment.update(cash_user_id: current_user.id, cash: true, state: 'prepaid')

      redirect_back(fallback_location: root_path, notice: 'Oznaczono jako zapłacone')
    else
      redirect_back(fallback_location: root_path, alert: 'Nie masz uprawnień')
    end
  end

  def charge
    payment = find_payment_for_charge

    if payment.payable.is_a?(Events::Db::SignUpRecord)
      unless payment.payable
        return redirect_to(competition_sign_ups_path(payment.payable.competition_record.id), alert: 'Twój zapis został usunięty, spróbuj zapisać się ponownie!')
      end
      if ::Events::Competitions::SignUps::Limiter.new(payment.payable.competition_record).reached?
        return redirect_to(competition_sign_ups_path(payment.payable.competition_record.id), alert: 'Limit zapisów został wykorzystany!')
      end
    end
    if payment.payable.is_a?(Training::Supplementary::SignUpRecord)
      unless payment.payable
        return redirect_to(supplementary_course_path(payment.payable.course.id), alert: 'Twój zapis został usunięty, spróbuj zapisać się ponownie!')
      end
      if Training::Supplementary::Limiter.new(payment.payable.course).reached?
        return redirect_to(supplementary_course_path(payment.payable.course.id), alert: 'Limit zapisów został wykorzystany!')
      end
    end

    result = Payments::CreatePayment.new(payment: payment).create
    result.success do |payment_url:|
      payment.update(payment_url: payment_url)
      redirect_to payment_url, allow_other_host: true
    end
    result.wrong_payment_url { |message:| redirect_to root_path, alert: message }
    result.dotpay_request_error { |message:| redirect_to root_path, alert: message }
  end

  private

  def find_payment_for_charge
    Db::Payment.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    logger.warn({
      event: 'payment_charge_not_found',
      payment_id: params[:id].to_s[/\A[0-9]{1,20}\z/],
      request_id: request.request_id,
      method: request.request_method,
      signed_in: user_signed_in?,
      referrer: charge_referrer_source
    }.to_json)
    raise
  end

  def charge_referrer_source
    return 'absent' if request.referer.blank?

    referrer = URI.parse(request.referer)
    return 'invalid' unless referrer.is_a?(URI::HTTP) && referrer.host.present?

    referrer.host.casecmp?(request.host) ? 'same_host' : 'external'
  rescue URI::InvalidURIError
    'invalid'
  end
end
