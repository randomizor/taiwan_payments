# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Maps between readable symbols and NewebPay's names. NewebPay has two
    # vocabularies: the parameters that switch a method on at checkout, and
    # the PaymentType it reports afterwards. They mostly agree.
    module PaymentMethods
      # Checkout parameters that take 1 to show the method on the payment page.
      SWITCHES = {
        credit: "CREDIT",
        apple_pay: "APPLEPAY",
        # NewebPay kept Google Pay's old name for the switch, and reports the
        # payment as GOOGLEPAY.
        google_pay: "ANDROIDPAY",
        samsung_pay: "SAMSUNGPAY",
        union_pay: "UNIONPAY",
        amex: "CREDITAE",
        line_pay: "LINEPAY",
        web_atm: "WEBATM",
        atm: "VACC",
        cvs: "CVS",
        barcode: "BARCODE",
        esun_wallet: "ESUNWALLET",
        taiwan_pay: "TAIWANPAY",
        twqr: "TWQR",
        bitopro: "BITOPRO",
        alipay: "EZPALIPAY",
        wechat_pay: "EZPWECHAT"
      }.freeze

      # PaymentType values that no on/off switch produces: store pickup and
      # the two buy-now-pay-later services, which take richer settings.
      REPORTED_ONLY = {store_pickup: "CVSCOM", aftee: "AFTEE", oppay: "OPPAY"}.freeze

      # Card wallets arrive as PaymentType=CREDIT and are told apart by
      # PaymentMethod, which adds "_FOREIGN" for cards issued abroad.
      CARD_METHODS = {"APPLEPAY" => :apple_pay, "GOOGLEPAY" => :google_pay, "SAMSUNGPAY" => :samsung_pay, "UNIONPAY" => :union_pay}.freeze

      # The manual spells these two without the P in its query section.
      REPORTED_ALIASES = {"EZALIPAY" => :alipay, "EZWECHAT" => :wechat_pay}.freeze

      # The methods the e-wallet refund API accepts.
      REFUNDABLE_WALLETS = %i[esun_wallet line_pay taiwan_pay twqr alipay wechat_pay].freeze

      module_function

      # Accepts our symbol or NewebPay's own spelling so code copied from
      # vendor docs keeps working.
      #
      # @return [String] the checkout parameter, e.g. "VACC"
      def to_switch(value, field)
        text = value.to_s
        SWITCHES.each { |symbol, vendor| return vendor if symbol.to_s == text.downcase || vendor.casecmp?(text) }

        Validation.one_of!(value, SWITCHES.keys, field)
      end

      # @param payment_type [String] PaymentType, e.g. "CREDIT", "VACC"
      # @param card_method [String, nil] PaymentMethod, e.g. "APPLEPAY_FOREIGN"
      # @return [Symbol, nil] nil for a method this version does not know yet
      def from_vendor(payment_type, card_method = nil)
        wallet = CARD_METHODS[card_method.to_s.split("_").first.to_s.upcase]
        return wallet if wallet

        vendor = payment_type.to_s.upcase
        SWITCHES.merge(REPORTED_ONLY).key(vendor) || REPORTED_ALIASES[vendor]
      end
    end
  end
end
