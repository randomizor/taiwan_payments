# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Where and how the customer pays when the method is not instant.
    #
    # @!attribute payment_method [Symbol] :atm, :cvs or :barcode
    # @!attribute bank_code [String, nil] ATM: bank to transfer to
    # @!attribute virtual_account [String, nil] ATM: account to transfer to
    # @!attribute payment_no [String, nil] CVS: code typed into the store kiosk
    # @!attribute barcodes [Array<String>] BARCODE: three barcode segments
    # @!attribute expires_at [Time, nil] payment deadline
    PaymentInstructions = Data.define(:payment_method, :bank_code, :virtual_account, :payment_no, :barcodes, :expires_at)

    # A verified callback from ECPay about a payment. The same shape arrives at
    # ReturnURL (paid), OrderResultURL (browser copy of the result) and
    # PaymentInfoURL (ATM/CVS/barcode payment code issued).
    # Reference: https://developers.ecpay.com.tw/?p=2878
    class PaymentNotification
      # ECPay retries the webhook until the response body is exactly this.
      ACK = "1|OK"
      PAID_CODE = "1"
      # RtnCode values meaning "a payment code was issued; the customer has not
      # paid yet": 2 for ATM, 10100073 for convenience store code and barcode.
      CODE_ISSUED = %w[2 10100073].freeze

      # @return [Hash{String => String}] every field exactly as ECPay sent it
      attr_reader :raw

      def initialize(raw)
        @raw = raw.to_h { |name, value| [name.to_s, value.to_s] }.freeze
      end

      def [](vendor_field)
        raw[vendor_field.to_s]
      end

      def merchant_id = raw["MerchantID"]

      # @return [String] your order number (MerchantTradeNo)
      def order_no = raw["MerchantTradeNo"]

      # @return [String] ECPay's transaction number (TradeNo), needed for refunds
      def trade_no = raw["TradeNo"]

      # @return [Integer] TWD (TradeAmt)
      def amount = raw["TradeAmt"].to_i

      # @return [String] RtnCode
      def status_code = raw["RtnCode"]

      # @return [String] RtnMsg, usually Chinese
      def message = raw["RtnMsg"]

      # @return [String] ECPay's detailed type, e.g. "Credit_CreditCard"
      def payment_type = raw["PaymentType"]

      # @return [Symbol, nil] e.g. :credit, :atm
      def payment_method = PaymentMethods.from_vendor(payment_type)

      # @return [Time, nil] PaymentDate
      def paid_at = TaipeiTime.parse(raw["PaymentDate"])

      # @return [Time, nil] TradeDate
      def ordered_at = TaipeiTime.parse(raw["TradeDate"])

      # @return [Integer] ECPay's fee for this payment in TWD (PaymentTypeChargeFee)
      def fee = raw["PaymentTypeChargeFee"].to_i

      def store_id = raw["StoreID"]

      # @return [Array<String>] CustomField1-4 as sent at checkout
      def custom_fields = (1..4).map { |index| raw["CustomField#{index}"].to_s }

      # A merchant can press "simulate payment" in ECPay's back office, in
      # production too. ECPay then sends RtnCode=1 with SimulatePaid=1 and pays
      # out nothing, so shipping on it gives goods away.
      def simulated? = raw["SimulatePaid"] == "1"

      # True only for a real, completed payment. Simulated payments are
      # excluded; check {#simulated?} if a test flow needs them.
      def paid? = status_code == PAID_CODE && !simulated?

      # A payment code or virtual account was issued and the customer still
      # has to pay. A separate paid notification follows later.
      def awaiting_payment? = CODE_ISSUED.include?(status_code)

      def failed? = !paid? && !simulated? && !awaiting_payment?

      # @return [Symbol] :paid, :simulated, :awaiting_payment or :failed
      def status
        return :simulated if simulated?
        return :paid if paid?

        awaiting_payment? ? :awaiting_payment : :failed
      end

      # @return [PaymentInstructions, nil] present when {#awaiting_payment?}
      def payment_instructions
        return nil unless awaiting_payment?

        PaymentInstructions.new(
          payment_method: payment_method,
          bank_code: presence(raw["BankCode"]),
          virtual_account: presence(raw["vAccount"]),
          payment_no: presence(raw["PaymentNo"]),
          barcodes: [raw["Barcode1"], raw["Barcode2"], raw["Barcode3"]].map(&:to_s).reject(&:empty?),
          # ATM deadlines are a bare date and run to the end of that day.
          expires_at: TaipeiTime.parse(raw["ExpireDate"], end_of_day: true)
        )
      end

      # @return [String] the body your webhook must answer with
      def ack = ACK

      def inspect
        "#<#{self.class.name} order_no=#{order_no.inspect} status=#{status.inspect} amount=#{amount}>"
      end

      private

      def presence(value)
        value.to_s.empty? ? nil : value
      end
    end
  end
end
