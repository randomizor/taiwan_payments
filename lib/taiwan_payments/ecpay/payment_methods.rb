# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Maps between readable symbols and ECPay's ChoosePayment / PaymentType names.
    module PaymentMethods
      VENDOR_NAMES = {
        all: "ALL",
        credit: "Credit",
        twqr: "TWQR",
        web_atm: "WebATM",
        atm: "ATM",
        cvs: "CVS",
        barcode: "BARCODE",
        apple_pay: "ApplePay",
        bnpl: "BNPL",
        weixin: "WeiXin",
        digital_payment: "DigitalPayment"
      }.freeze

      module_function

      # Accepts our symbol or ECPay's own spelling so code copied from vendor
      # docs keeps working.
      def to_vendor(value, field)
        text = value.to_s
        VENDOR_NAMES.each { |symbol, vendor| return vendor if symbol.to_s == text.downcase || vendor.casecmp?(text) }

        Validation.one_of!(value, VENDOR_NAMES.keys, field, "ChoosePayment")
      end

      # @param payment_type [String] e.g. "Credit_CreditCard", "ATM_LAND"
      # @return [Symbol, nil] nil for a method this version does not know yet
      def from_vendor(payment_type)
        family = payment_type.to_s.split("_", 2).first.to_s
        VENDOR_NAMES.find { |_, vendor| vendor.casecmp?(family) }&.first
      end
    end
  end
end
