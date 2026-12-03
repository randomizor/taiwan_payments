# frozen_string_literal: true

require_relative "ezpay/aes_cipher"
require_relative "ezpay/signature"
require_relative "ezpay/invoice_mapper"
require_relative "ezpay/invoice_client"

module TaiwanPayments
  # ezPay (簡單付電子發票, formerly Pay2go 智付寶). E-invoices only: it is the
  # invoice product of the platform behind NewebPay, with its own merchants
  # and keys.
  #
  # Experimental: built from the official manuals and tested offline, but not
  # yet verified against ezPay's test environment.
  module EzPay
  end
end
