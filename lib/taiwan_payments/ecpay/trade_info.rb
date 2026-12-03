# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # The state of one order as reported by QueryTradeInfo/V5.
    # Reference: https://developers.ecpay.com.tw/?p=2890
    class TradeInfo
      UNPAID = "0"
      PAID = "1"

      # @return [Hash{String => String}] every field exactly as ECPay sent it
      attr_reader :raw

      def initialize(raw)
        @raw = raw.freeze
      end

      def [](vendor_field)
        raw[vendor_field.to_s]
      end

      def order_no = raw["MerchantTradeNo"]

      def trade_no = raw["TradeNo"]

      def amount = raw["TradeAmt"].to_i

      # @return [String] TradeStatus: "0" unpaid, "1" paid, anything else is a failure code
      def status_code = raw["TradeStatus"]

      # @return [Symbol] :unpaid, :paid or :failed
      def status
        case status_code
        when UNPAID then :unpaid
        when PAID then :paid
        else :failed
        end
      end

      def paid? = status == :paid

      def unpaid? = status == :unpaid

      def failed? = status == :failed

      def payment_type = raw["PaymentType"]

      def payment_method = PaymentMethods.from_vendor(payment_type)

      def paid_at = TaipeiTime.parse(raw["PaymentDate"])

      def ordered_at = TaipeiTime.parse(raw["TradeDate"])

      def fee = raw["PaymentTypeChargeFee"].to_i

      def item_name = raw["ItemName"]

      def custom_fields = (1..4).map { |index| raw["CustomField#{index}"].to_s }

      def inspect
        "#<#{self.class.name} order_no=#{order_no.inspect} status=#{status.inspect} amount=#{amount}>"
      end
    end

    # Outcome of a credit card capture, refund or cancellation (DoAction).
    CreditActionResult = Data.define(:order_no, :trade_no, :message, :raw)
  end
end
