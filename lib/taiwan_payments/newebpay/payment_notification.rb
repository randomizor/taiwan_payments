# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # A verified, decrypted callback from NewebPay about a payment. The same
    # shape arrives at NotifyURL (server to server), ReturnURL (the browser
    # after paying) and CustomerURL (the browser, once an ATM/CVS/barcode
    # payment code has been issued).
    # Reference: manual NDNF-1.2.6, sections 4.2.2 and 4.2.3.
    class PaymentNotification
      SUCCESS = "SUCCESS"
      # Not in the manual. NewebPay's own WooCommerce plugin and several
      # long-lived shop modules accept these on callbacks for a payment code
      # that was issued, so they are read as "not paid yet", never as failure.
      PENDING_STATUSES = %w[CUSTOM GETTING].freeze
      # TradeStatus is only sent for buy-now-pay-later payments.
      BNPL_PAID = "1"
      BNPL_FAILED = "2"
      STORE_PICKUP = "CVSCOM"
      # The manual asks for no particular body, only that the endpoint answers.
      ACK = "OK"

      # @return [Hash{String => String}] Status, Message and every field of
      #   Result, exactly as NewebPay sent them
      attr_reader :raw

      def initialize(raw)
        @raw = raw.to_h { |name, value| [name.to_s, value] }.freeze
      end

      def [](vendor_field)
        raw[vendor_field.to_s]
      end

      def merchant_id = raw["MerchantID"]

      # @return [String] your order number (MerchantOrderNo)
      def order_no = raw["MerchantOrderNo"]

      # @return [String] NewebPay's transaction number (TradeNo)
      def trade_no = raw["TradeNo"]

      # @return [Integer] TWD (Amt)
      def amount = raw["Amt"].to_i

      # @return [String] Status: "SUCCESS" or an error code such as "MPG03009"
      def status_code = raw["Status"]

      # @return [String] Message, usually Chinese
      def message = raw["Message"]

      # @return [String] NewebPay's name for the method, e.g. "CREDIT", "VACC"
      def payment_type = raw["PaymentType"]

      # @return [Symbol, nil] e.g. :credit, :atm, :apple_pay
      def payment_method = PaymentMethods.from_vendor(payment_type, raw["PaymentMethod"])

      # @return [Time, nil] PayTime
      def paid_at = TaipeiTime.parse(raw["PayTime"])

      # A store pickup order (超商取貨). NewebPay sends it when the order is
      # placed, with no PayTime: the customer pays at the counter on
      # collection, or not at all when TradeType is 3.
      def store_pickup? = payment_type == STORE_PICKUP

      # NewebPay has no "simulate payment" field in its callbacks: its test
      # back office can trigger one, and only the wording of Message shows
      # it. Present so that code handling ECPay and NewebPay alike can ask
      # either.
      def simulated? = false

      # True only when money has moved. SUCCESS alone is not enough: the
      # "payment code issued" callback and a buy-now-pay-later payment that is
      # still under review both say SUCCESS. What sets a payment apart is
      # PayTime and, for buy-now-pay-later, TradeStatus=1.
      def paid?
        status_code == SUCCESS && !paid_at.nil? && raw.fetch("TradeStatus", BNPL_PAID) == BNPL_PAID
      end

      # A payment code or virtual account was issued, a store pickup order was
      # placed, or a buy-now-pay-later payment is under review. If the
      # customer pays, a separate paid notification follows.
      def awaiting_payment?
        return false if paid? || raw["TradeStatus"] == BNPL_FAILED

        status_code == SUCCESS || PENDING_STATUSES.include?(status_code)
      end

      def failed? = !paid? && !awaiting_payment?

      # @return [Symbol] :paid, :awaiting_payment or :failed
      def status
        return :paid if paid?

        awaiting_payment? ? :awaiting_payment : :failed
      end

      # @return [PaymentInstructions, nil] present when a payment code was issued
      def payment_instructions
        codes = [raw["CodeNo"], raw["Barcode_1"], raw["Barcode_2"], raw["Barcode_3"]].map(&:to_s)
        return nil if !awaiting_payment? || codes.all?(&:empty?)

        PaymentInstructions.new(
          payment_method: payment_method,
          bank_code: presence(raw["BankCode"]),
          # CodeNo is the account to transfer to for ATM, and the code typed
          # into the kiosk for a convenience store.
          virtual_account: (presence(raw["CodeNo"]) if payment_method == :atm),
          payment_no: (presence(raw["CodeNo"]) unless payment_method == :atm),
          barcodes: codes.drop(1).reject(&:empty?),
          expires_at: expires_at
        )
      end

      # @return [String] a body to answer the callback with
      def ack = ACK

      def inspect
        "#<#{self.class.name} order_no=#{order_no.inspect} status=#{status.inspect} amount=#{amount}>"
      end

      private

      # ExpireDate is a date and ExpireTime, when sent, the time of day as
      # six digits. Without a time the deadline runs to the end of the day.
      def expires_at
        hour, minute, second = raw["ExpireTime"].to_s.scan(/\d\d/)
        time = second ? " #{hour}:#{minute}:#{second}" : ""
        TaipeiTime.parse("#{raw["ExpireDate"]}#{time}", end_of_day: true)
      end

      def presence(value)
        value.to_s.empty? ? nil : value
      end
    end
  end
end
