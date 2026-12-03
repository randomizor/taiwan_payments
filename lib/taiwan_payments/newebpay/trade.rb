# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # The state of one order as reported by QueryTradeInfo. (`TradeInfo` is
    # taken: at NewebPay it names the encrypted field of a checkout.)
    # Reference: manual NDNF-1.2.6, section 4.3.2.
    class Trade
      STATUSES = {"0" => :unpaid, "1" => :paid, "2" => :failed, "3" => :cancelled, "6" => :refunded}.freeze
      # CloseStatus and BackStatus count the same steps, for a capture and
      # for a refund.
      SETTLEMENT_STEPS = {"0" => :none, "1" => :pending, "2" => :processing, "3" => :completed, "4" => :failed}.freeze

      # @return [Hash{String => String}] every field of Result as NewebPay sent it
      attr_reader :raw

      def initialize(raw)
        @raw = raw.freeze
      end

      def [](vendor_field)
        raw[vendor_field.to_s]
      end

      def order_no = raw["MerchantOrderNo"]

      def trade_no = raw["TradeNo"]

      def amount = raw["Amt"].to_i

      # @return [String] TradeStatus: "0" unpaid, "1" paid, "2" failed, "3" cancelled, "6" refunded
      def status_code = raw["TradeStatus"]

      # @return [Symbol] :unpaid, :paid, :failed, :cancelled or :refunded. A
      #   code this version does not know reads as :failed, so that nothing
      #   ships on it.
      def status = STATUSES.fetch(status_code, :failed)

      def paid? = status == :paid

      def unpaid? = status == :unpaid

      def failed? = status == :failed

      def cancelled? = status == :cancelled

      def refunded? = status == :refunded

      def payment_type = raw["PaymentType"]

      def payment_method = PaymentMethods.from_vendor(payment_type, raw["PaymentMethod"])

      def paid_at = TaipeiTime.parse(raw["PayTime"])

      def ordered_at = TaipeiTime.parse(raw["CreateTime"])

      # Card payments only. A refund is possible once this is :completed.
      #
      # @return [Symbol, nil] :none, :pending, :processing, :completed or :failed (CloseStatus)
      def capture_status = SETTLEMENT_STEPS[raw["CloseStatus"]]

      # @return [Symbol, nil] :none, :pending, :processing, :completed or :failed (BackStatus)
      def refund_status = SETTLEMENT_STEPS[raw["BackStatus"]]

      # @return [Integer, nil] TWD that can still be refunded to the card (BackBalance)
      def refundable_amount = Money.whole_number(raw["BackBalance"].to_s)

      def inspect
        "#<#{self.class.name} order_no=#{order_no.inspect} status=#{status.inspect} amount=#{amount}>"
      end
    end

    # Outcome of a credit card capture, refund or cancellation.
    #
    # @!attribute status_code [String] "SUCCESS", or "TRA20001" when the bank
    #   will process a cancelled authorisation in its next batch
    CreditActionResult = Data.define(:order_no, :trade_no, :amount, :status_code, :message, :raw) do
      # Accepted, and waiting for the bank's batch run.
      def pending? = status_code != PaymentNotification::SUCCESS
    end

    # Outcome of an e-wallet refund.
    WalletRefundResult = Data.define(:order_no, :trade_no, :amount, :refunded_at, :message, :raw)
  end
end
