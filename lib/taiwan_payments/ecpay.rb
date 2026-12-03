# frozen_string_literal: true

require_relative "ecpay/check_mac_value"
require_relative "ecpay/aes_cipher"
require_relative "ecpay/response_body"
require_relative "ecpay/payment_methods"
require_relative "ecpay/checkout"
require_relative "ecpay/payment_notification"
require_relative "ecpay/trade_info"
require_relative "ecpay/payment_client"
require_relative "ecpay/invoice_mapper"
require_relative "ecpay/invoice_client"

module TaiwanPayments
  # ECPay (綠界科技). Payments and e-invoicing are separate ECPay products with
  # separate merchant keys, so each has its own client.
  module ECPay
  end
end
