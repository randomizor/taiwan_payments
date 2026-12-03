# frozen_string_literal: true

module TaiwanPayments
  # Controller concern for the endpoints vendors call back.
  #
  #   class Webhooks::EcpayController < ApplicationController
  #     include TaiwanPayments::Webhooks
  #
  #     def payment
  #       notification = ecpay_payment_notification
  #       Order.find_by!(number: notification.order_no).mark_paid! if notification.paid?
  #       render_ecpay_ack
  #     end
  #   end
  #
  # Give callbacks a controller of their own: including this switches CSRF
  # protection off for the whole controller.
  module Webhooks
    extend ActiveSupport::Concern

    included do
      # Callbacks are posted by the vendor's servers, or by the customer's
      # browser from the vendor's domain, so they can never carry this app's
      # CSRF token. The signature check takes its place. API-only
      # controllers have no CSRF protection to skip.
      skip_forgery_protection if respond_to?(:skip_forgery_protection)

      # A callback that verifies but cannot be decrypted is no more
      # trustworthy than one that fails to verify.
      rescue_from TaiwanPayments::SignatureError, TaiwanPayments::DecryptionError, with: :reject_unverified_callback
    end

    private

    # @param client [ECPay::PaymentClient] defaults to the configured one
    # @return [ECPay::PaymentNotification] verified against the merchant's keys
    # @raise [SignatureError] answered with HTTP 400 unless the action rescues it
    def ecpay_payment_notification(client = TaiwanPayments.ecpay_payments)
      # request_parameters is the POST body alone. `params` also carries
      # route and query-string values, which ECPay never signed.
      client.notification(request.request_parameters)
    end

    # ECPay keeps retrying a callback until it reads exactly this body.
    def render_ecpay_ack
      render plain: ECPay::PaymentNotification::ACK
    end

    # @param client [NewebPay::PaymentClient] defaults to the configured one
    # @return [NewebPay::PaymentNotification] verified and decrypted with the merchant's keys
    # @raise [SignatureError, DecryptionError] answered with HTTP 400 unless the action rescues it
    def newebpay_payment_notification(client = TaiwanPayments.newebpay_payments)
      client.notification(request.request_parameters)
    end

    # For NotifyURL. NewebPay counts a notification as delivered only on
    # HTTP 200, and gives up after three more attempts.
    def render_newebpay_ack
      render plain: NewebPay::PaymentNotification::ACK
    end

    def reject_unverified_callback(error)
      # Wrong keys make every callback fail this way, and the vendor's
      # retries are the only other sign of it.
      logger&.warn("[taiwan_payments] rejected a callback: #{error.message_en}")
      head :bad_request
    end
  end
end
