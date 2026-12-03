# frozen_string_literal: true

require_relative "newebpay/aes_cipher"
require_relative "newebpay/signature"
require_relative "newebpay/response_body"
require_relative "newebpay/payment_methods"
require_relative "newebpay/checkout"
require_relative "newebpay/payment_notification"
require_relative "newebpay/trade"
require_relative "newebpay/payment_client"

module TaiwanPayments
  # NewebPay (藍新金流, formerly Spgateway 智付通). Payments only for now;
  # its e-invoice product is ezPay, a separate service with separate keys.
  #
  # Experimental: built from the official manual and tested offline, but not
  # yet verified against NewebPay's test environment.
  module NewebPay
  end
end
