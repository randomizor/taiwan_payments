# frozen_string_literal: true

module TaiwanPayments
  # A Taiwanese e-invoice (電子發票) to be issued, described independently of
  # the vendor that will issue it. See docs/taiwan-payments-101.md for the
  # concepts (carriers, donation codes, tax IDs).
  #
  # @example Consumer invoice saved to the buyer's mobile barcode carrier
  #   TaiwanPayments::Invoice.new(
  #     order_no: "ORD1001",
  #     buyer: {email: "buyer@example.com"},
  #     carrier: "/ABC+123",
  #     items: [{name: "Oolong tea", quantity: 2, unit_price: 500}]
  #   )
  class Invoice
    TAX_TYPES = %i[taxable zero_rated exempt mixed].freeze
    ITEM_TAX_TYPES = %i[taxable zero_rated exempt].freeze
    CUSTOMS_CLEARANCE = %i[customs non_customs].freeze
    DONATION_CODE = /\A\d{3,7}\z/

    # Who the invoice is made out to. Everything is optional for a consumer
    # invoice except a way to notify them (vendors require email or phone).
    # A `tax_id` (統一編號) makes it a business invoice.
    Buyer = Data.define(:name, :email, :phone, :address, :tax_id, :customer_id)

    class Buyer
      def self.coerce(value)
        value.is_a?(Buyer) ? value : new(**value.to_h.transform_keys(&:to_sym))
      end

      def initialize(name: nil, email: nil, phone: nil, address: nil, tax_id: nil, customer_id: nil)
        values = {name:, email:, phone:, address:, tax_id:, customer_id:}
        super(**values.transform_values { |value| value.to_s.strip.then { |text| text.empty? ? nil : text } })
      end
    end

    # 載具: where a paperless invoice is stored so the buyer can claim lottery
    # prizes. `:member` is the issuing vendor's own carrier, keyed by the
    # buyer's email or phone and needing no number.
    Carrier = Data.define(:type, :number)

    class Carrier
      TYPES = %i[member mobile_barcode citizen_certificate].freeze
      # Formats are fixed by the Ministry of Finance.
      FORMATS = {mobile_barcode: %r{\A/[0-9A-Z+\-.]{7}\z}, citizen_certificate: /\A[A-Z]{2}\d{14}\z/}.freeze
      FORMAT_HINTS = {
        mobile_barcode: ["must be '/' followed by 7 of 0-9, A-Z, + - .", "必須為 / 開頭加上 7 碼（0-9、A-Z、+、-、.）",
          "「/」に続けて 7 文字（0-9、A-Z、+、-、.）である必要があります"],
        citizen_certificate: ["must be 2 capital letters followed by 14 digits", "必須為 2 碼大寫英文加 14 碼數字",
          "大文字の英字 2 文字に続けて数字 14 桁である必要があります"]
      }.freeze

      def self.member = new(type: :member)

      def self.mobile_barcode(number) = new(type: :mobile_barcode, number: number)

      def self.citizen_certificate(number) = new(type: :citizen_certificate, number: number)

      # Accepts a Carrier, a type symbol, `{type:, number:}`, or just the
      # number, whose format identifies its type.
      def self.coerce(value)
        case value
        when Carrier then value
        when Symbol then new(type: value)
        when Hash then new(**value.transform_keys(&:to_sym))
        else
          type = FORMATS.find { |_, format| format.match?(value.to_s) }&.first
          type ? new(type: type, number: value.to_s) : mobile_barcode(value)
        end
      end

      def initialize(type:, number: nil)
        type = Validation.one_of!(type.to_s.to_sym, TYPES, :carrier)
        number = number.to_s.strip
        if (format = FORMATS[type])
          Validation.format!(number, format, :carrier, type, *FORMAT_HINTS.fetch(type))
        end
        super(type: type, number: number.empty? ? nil : number)
      end
    end

    # One invoice line. Prices include tax, which is how consumer prices are
    # quoted in Taiwan.
    Item = Data.define(:name, :quantity, :unit, :unit_price, :amount, :tax_type, :remark)

    class Item
      # 式 ("lot") is the customary unit when nothing more specific applies,
      # for example services and shipping.
      DEFAULT_UNIT = "式"

      def self.coerce(value)
        value.is_a?(Item) ? value : new(**value.to_h.transform_keys(&:to_sym))
      end

      # @param amount [Numeric, nil] line total; defaults to quantity x unit_price
      # @param tax_type [Symbol, nil] only needed on a :mixed invoice
      def initialize(name:, unit_price:, quantity: 1, unit: DEFAULT_UNIT, amount: nil, tax_type: nil, remark: nil)
        Validation.present!(name, :"items.name")
        quantity = Decimal.parse(quantity, :"items.quantity")
        unit_price = Decimal.parse(unit_price, :"items.unit_price")
        amount = amount.nil? ? quantity * unit_price : Decimal.parse(amount, :"items.amount")
        unless quantity.positive?
          Validation.fail!(:"items.quantity", "items.quantity must be greater than 0 (#{name})", "items.quantity 必須大於 0（#{name}）",
            "items.quantity は 0 より大きい必要があります（#{name}）")
        end
        tax_type = Validation.one_of!(tax_type.to_sym, ITEM_TAX_TYPES, :"items.tax_type") if tax_type

        super(name: name.to_s, quantity:, unit: unit.to_s, unit_price:, amount:, tax_type:, remark: remark&.to_s)
      end
    end

    attr_reader :order_no, :buyer, :carrier, :donation_code, :items, :tax_type, :customs_clearance,
      :zero_tax_rate_reason, :remark

    # @param order_no [String] your unique reference for this invoice
    # @param items [Array<Item, Hash>]
    # @param buyer [Buyer, Hash]
    # @param carrier [Carrier, Symbol, String, Hash, false, nil] nil picks a
    #   sensible default (see below); false means no carrier
    # @param donation_code [String, nil] 捐贈碼 of the charity receiving the invoice
    # @param print [Boolean, nil] the buyer gets a printed copy; nil picks a default
    # @param tax_type [Symbol] one of TAX_TYPES
    # @param customs_clearance [Symbol, nil] :customs or :non_customs, for zero-rated sales
    # @param zero_tax_rate_reason [String, Integer, nil] statutory reason code for zero-rated sales
    # @param remark [String, nil] printed on the invoice
    def initialize(order_no:, items:, buyer: {}, carrier: nil, donation_code: nil, print: nil, tax_type: :taxable,
      customs_clearance: nil, zero_tax_rate_reason: nil, remark: nil)
      @order_no = Validation.present!(order_no, :order_no).to_s
      @buyer = Buyer.coerce(buyer)
      @items = (items.is_a?(Hash) ? [items] : Array(items)).map { |item| Item.coerce(item) }.freeze
      @donation_code = donation_code.to_s.strip.then { |code| code.empty? ? nil : code }
      @tax_type = Validation.one_of!(tax_type.to_s.to_sym, TAX_TYPES, :tax_type)
      @customs_clearance = customs_clearance && Validation.one_of!(customs_clearance.to_sym, CUSTOMS_CLEARANCE, :customs_clearance)
      @zero_tax_rate_reason = zero_tax_rate_reason&.to_s
      @remark = remark&.to_s
      @carrier = resolve_carrier(carrier, print)
      # A business invoice with no carrier has to be handed over on paper.
      @print = if print.nil?
        business? && @carrier.nil?
      else
        (print ? true : false)
      end
      validate!
      freeze
    end

    # @return [Boolean] true when the buyer gave a tax ID (B2B invoice)
    def business? = !buyer.tax_id.nil?

    def donation? = !donation_code.nil?

    def print? = @print

    # @return [Integer] invoice total in TWD, tax included
    def total
      Decimal.round(items.sum(0r, &:amount))
    end

    private

    # A consumer invoice must end up somewhere the buyer can reach it: a
    # carrier, a charity, or paper. When the caller picks none of these, the
    # vendor's member carrier is used, which stores the invoice and notifies
    # the buyer by email or SMS. That is what Taiwanese online shops normally
    # do, and it spares newcomers from issuing an invoice nobody can claim.
    def resolve_carrier(carrier, print)
      return nil if carrier == false
      return Carrier.coerce(carrier) unless carrier.nil?

      Carrier.member unless business? || donation? || print
    end

    def validate!
      Validation.fail!(:items, "items must contain at least one item", "items 至少需要一個品項", "items には少なくとも 1 つの品目が必要です") if items.empty?
      unless total.positive?
        Validation.fail!(:items, "invoice total must be greater than 0 (got #{total})", "發票總金額必須大於 0（目前 #{total}）",
          "発票の合計金額は 0 より大きい必要があります（現在 #{total}）")
      end
      if buyer.tax_id
        Validation.format!(buyer.tax_id, TaxId::FORMAT, :"buyer.tax_id", "統一編號", "must be 8 digits", "必須為 8 碼數字",
          "8 桁の数字である必要があります")
      end
      validate_donation!
      validate_mixed_tax!
    end

    def validate_donation!
      return unless donation?

      Validation.format!(donation_code, DONATION_CODE, :donation_code, "捐贈碼", "must be 3 to 7 digits", "必須為 3 至 7 碼數字",
        "3〜7 桁の数字である必要があります")
      if business?
        Validation.fail!(:donation_code, "an invoice with a tax ID cannot be donated", "有統一編號的發票不可捐贈",
          "統一編号のある発票は寄付できません")
      end
      Validation.fail!(:print, "a donated invoice cannot be printed", "捐贈的發票不可列印", "寄付する発票は印刷できません") if print?
    end

    def validate_mixed_tax!
      return unless tax_type == :mixed && items.any? { |item| item.tax_type.nil? }

      Validation.fail!(:"items.tax_type", "every item on a :mixed invoice needs its own tax_type", "混合稅率發票的每個品項都必須指定 tax_type",
        ":mixed の発票では、すべての品目に tax_type を指定する必要があります")
    end
  end

  # An invoice that has been issued.
  #
  # @!attribute invoice_no [String] 發票號碼, two letters and eight digits
  # @!attribute issued_at [Time, nil]
  # @!attribute random_number [String] 隨機碼, printed on the invoice and used to look it up
  # @!attribute raw [Hash] the vendor's response
  InvoiceResult = Data.define(:invoice_no, :issued_at, :random_number, :raw)

  # A credit note (折讓) issued against an invoice.
  #
  # @!attribute remaining_amount [Integer] what can still be credited against the invoice
  AllowanceResult = Data.define(:allowance_no, :invoice_no, :issued_at, :remaining_amount, :raw)

  # An invoice held by the vendor for later issuing.
  ScheduledInvoice = Data.define(:reference, :raw)

  # An issued invoice as the vendor has it on record.
  InvoiceRecord = Data.define(:invoice_no, :order_no, :total, :tax_amount, :issued_at, :random_number, :buyer,
    :carrier_type, :carrier_number, :donation_code, :voided, :uploaded, :printed, :remaining_allowance_amount, :raw)

  class InvoiceRecord
    def voided? = voided

    # @return [Boolean] whether it has been reported to the Ministry of Finance
    def uploaded? = uploaded

    def printed? = printed
  end
end
