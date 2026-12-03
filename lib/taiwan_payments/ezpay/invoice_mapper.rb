# frozen_string_literal: true

module TaiwanPayments
  module EzPay
    # Translates between the provider-neutral invoice model and ezPay's
    # fields. ezPay's own rules are checked here so that a mistake reads as a
    # sentence instead of an INV code from the API.
    # Reference: manual EZP_INVI_1.2.2, chapters 4 to 8.
    module InvoiceMapper
      TAX_TYPES = {taxable: "1", zero_rated: "2", exempt: "3", mixed: "9"}.freeze
      CARRIER_TYPES = {mobile_barcode: "0", citizen_certificate: "1", member: "2"}.freeze
      CUSTOMS_CLEARANCE = {non_customs: "1", customs: "2"}.freeze
      # Taiwan's business tax (營業稅) for ordinary sales, in percent.
      TAX_RATE = 5
      GROSS = Rational(100 + TAX_RATE, 100)
      ISSUE_NOW = "1"
      HOLD = "0"
      ISSUE_ON_A_DAY = "3"
      # What ezPay's integrators send when a consumer gave no name: "consumer".
      CONSUMER = "消費者"
      ORDER_NO = /\A[A-Za-z0-9_]{1,20}\z/
      INVOICE_NO = /\A[A-Z]{2}\d{8}\z/
      # Items travel as five lists joined by this character.
      SEPARATOR = "|"

      # vendor field => [our name for it, maximum characters]
      LIMITS = {
        "BuyerAddress" => [:"buyer.address", 100],
        "BuyerEmail" => [:"buyer.email", 50],
        "CarrierNum" => [:carrier, 50],
        "Comment" => [:remark, 200]
      }.freeze
      BUYER_NAME_LIMITS = {"B2B" => 60, "B2C" => 30}.freeze
      ITEM_NAME_LIMIT = 30
      # ezPay counts these two in Chinese characters or, for text without
      # any, in the longer run of letters and digits.
      UNIT_LIMITS = {wide: 2, ascii: 6}.freeze
      REASON_LIMITS = {wide: 6, ascii: 20}.freeze

      module_function

      # @param hold [Boolean] store the invoice instead of issuing it
      # @param issue_on [Time, Date, String, nil] with hold, the day ezPay
      #   issues it by itself
      # @return [Hash] the fields of PostData_ for /Api/invoice_issue, in the
      #   order of the manual's own sample
      def issue(invoice, hold: false, issue_on: nil, extra: {})
        validate!(invoice)
        buyer = invoice.buyer
        category = invoice.business? ? "B2B" : "B2C"
        params = {
          "TransNum" => "",
          "MerchantOrderNo" => order_no!(invoice.order_no),
          "BuyerName" => buyer_name(buyer, category),
          "BuyerUBN" => buyer.tax_id.to_s,
          "BuyerAddress" => buyer.address.to_s,
          "BuyerEmail" => buyer.email.to_s,
          "Category" => category,
          "TaxType" => TAX_TYPES.fetch(invoice.tax_type)
        }
        params.merge!(amounts(invoice), delivery(invoice), items(invoice))
        params["ItemTaxType"] = invoice.items.map { |item| TAX_TYPES.fetch(item.tax_type) }.join(SEPARATOR) if invoice.tax_type == :mixed
        params.merge!(
          "Comment" => invoice.remark.to_s,
          "CreateStatusTime" => issue_on ? TaipeiTime.date(issue_on) : "",
          "Status" => issue_status(hold, issue_on)
        )
        check_limits!(params)
        params.merge(extra.transform_keys(&:to_s))
      end

      # @return [Hash] the fields of PostData_ for /Api/allowance_issue
      def allowance(invoice_no:, order_no:, items:, email: nil, confirm: true, extra: {})
        lines = (items.is_a?(Hash) ? [items] : Array(items)).map { |item| Invoice::Item.coerce(item) }
        Validation.fail!(:items, "items must contain at least one item", "items 至少需要一個品項", "items には少なくとも 1 つの品目が必要です") if lines.empty?
        lines.each { |item| validate_item_text!(item) }
        tax_type = allowance_tax_type(lines)
        totals = lines.map { |item| Decimal.round(item.amount) }
        sales = (tax_type == :taxable) ? before_tax(totals) : totals

        params = {
          "InvoiceNo" => invoice_no!(invoice_no),
          "MerchantOrderNo" => order_no!(order_no),
          "ItemName" => lines.map(&:name).join(SEPARATOR),
          "ItemCount" => list(lines.map(&:quantity)),
          "ItemUnit" => lines.map(&:unit).join(SEPARATOR),
          "ItemPrice" => list(lines.zip(sales).map { |item, amount| amount / item.quantity }),
          "ItemAmt" => sales.join(SEPARATOR)
        }
        # Only an invoice of mixed tax types needs this, and its items are
        # the ones that carry a tax type each.
        params["TaxTypeForMixed"] = TAX_TYPES.fetch(tax_type) if lines.first.tax_type
        params.merge!(
          "ItemTaxAmt" => totals.zip(sales).map { |total, amount| total - amount }.join(SEPARATOR),
          "TotalAmt" => totals.sum,
          "BuyerEmail" => Validation.max_length!(email.to_s, LIMITS.dig("BuyerEmail", 1), :email, "BuyerEmail"),
          "Status" => confirm ? "1" : "0"
        )
        params.merge(extra.transform_keys(&:to_s))
      end

      # @return [InvoiceRecord] built from an /Api/invoice_search response
      def record(fields)
        InvoiceRecord.new(
          invoice_no: fields["InvoiceNumber"],
          order_no: fields["MerchantOrderNo"],
          total: fields["TotalAmt"].to_i,
          tax_amount: fields["TaxAmt"].to_i,
          issued_at: TaipeiTime.parse(fields["CreateTime"]),
          random_number: fields["RandomNum"],
          buyer: Invoice::Buyer.new(name: fields["BuyerName"], email: fields["BuyerEmail"], phone: fields["BuyerPhone"],
            address: fields["BuyerAddress"], tax_id: fields["BuyerUBN"]),
          carrier_type: CARRIER_TYPES.key(fields["CarrierType"].to_s),
          carrier_number: blank_to_nil(fields["CarrierNum"]),
          donation_code: blank_to_nil(fields["LoveCode"]),
          voided: fields["InvoiceStatus"].to_s == "2",
          uploaded: fields["UploadStatus"].to_s == "1",
          printed: fields["PrintFlag"].to_s == "Y",
          # ezPay's lookup does not say what is left to credit.
          remaining_allowance_amount: nil,
          raw: fields.freeze
        )
      end

      def order_no!(value)
        Validation.format!(Validation.present!(value, :order_no, "MerchantOrderNo"), ORDER_NO, :order_no, "MerchantOrderNo",
          "must be 1 to 20 letters, digits or underscores", "必須為 1 至 20 碼英數字或底線",
          "英数字またはアンダースコア 1〜20 文字である必要があります").to_s
      end

      def invoice_no!(value)
        Validation.format!(value, INVOICE_NO, :invoice_no, "InvoiceNumber",
          "must be 2 capital letters followed by 8 digits", "必須為 2 碼大寫英文加 8 碼數字",
          "大文字の英字 2 文字に続けて数字 8 桁である必要があります").to_s
      end

      def reason!(value)
        Validation.present!(value, :reason, "InvalidReason")
        width!(value, REASON_LIMITS, :reason, "InvalidReason").to_s
      end

      def blank_to_nil(value)
        text = value.to_s
        text.empty? ? nil : text
      end

      def issue_status(hold, issue_on)
        return ISSUE_NOW unless hold

        issue_on ? ISSUE_ON_A_DAY : HOLD
      end

      # ezPay refuses an invoice without a name, consumer invoices included.
      # For a business with none the manual suggests its tax ID.
      def buyer_name(buyer, category)
        Validation.max_length!(buyer.name || buyer.tax_id || CONSUMER, BUYER_NAME_LIMITS.fetch(category), :"buyer.name", "BuyerName")
      end

      # What the buyer pays is the total, so the sale and its tax are worked
      # back from it. ezPay checks only that the three add up.
      def amounts(invoice)
        total = invoice.total
        # Outside a mixed invoice ezPay has no tax type per item.
        by_type = invoice.items.group_by { |item| (invoice.tax_type == :mixed) ? item.tax_type : invoice.tax_type }
        zero_rated = Decimal.round(by_type.fetch(:zero_rated, []).sum(0r, &:amount))
        exempt = Decimal.round(by_type.fetch(:exempt, []).sum(0r, &:amount))
        sales = Decimal.round((total - zero_rated - exempt) / GROSS)

        fields = {"TaxRate" => taxable?(invoice) ? TAX_RATE : 0}
        fields["CustomsClearance"] = CUSTOMS_CLEARANCE.fetch(invoice.customs_clearance) if invoice.customs_clearance
        fields["Amt"] = sales + zero_rated + exempt
        fields.merge!("AmtSales" => sales, "AmtZero" => zero_rated, "AmtFree" => exempt) if invoice.tax_type == :mixed
        fields.merge("TaxAmt" => total - fields["Amt"], "TotalAmt" => total)
      end

      def taxable?(invoice)
        %i[taxable mixed].include?(invoice.tax_type)
      end

      def delivery(invoice)
        carrier = invoice.carrier
        {
          "CarrierType" => carrier ? CARRIER_TYPES.fetch(carrier.type) : "",
          "CarrierNum" => carrier_number(invoice),
          "LoveCode" => invoice.donation_code.to_s,
          "PrintFlag" => invoice.print? ? "Y" : "N"
        }
      end

      # ezPay's own carrier has no number of its own: the merchant names the
      # buyer, and the same name is the same carrier next time.
      def carrier_number(invoice)
        carrier = invoice.carrier
        return "" unless carrier
        return carrier.number.to_s unless carrier.type == :member

        buyer = invoice.buyer
        (buyer.customer_id || buyer.email).to_s
      end

      # ezPay wants an invoice's lines priced after tax for a consumer and
      # before tax for a business, and checks that each subtotal is its
      # quantity times its price. A price before tax is seldom a whole
      # number, so it keeps its decimals and the subtotal follows from it.
      def items(invoice)
        lines = invoice.items
        lines.each { |item| validate_item!(item) }
        net = invoice.business? && invoice.tax_type == :taxable
        prices = lines.map { |item| net ? (item.unit_price / GROSS).round(Decimal::PLACES, half: :up) : item.unit_price }
        {
          "ItemName" => lines.map(&:name).join(SEPARATOR),
          "ItemCount" => list(lines.map(&:quantity)),
          "ItemUnit" => lines.map(&:unit).join(SEPARATOR),
          "ItemPrice" => list(prices),
          "ItemAmt" => list(lines.zip(prices).map { |item, price| item.quantity * price })
        }
      end

      def list(numbers)
        numbers.map { |number| Decimal.plain(number) }.join(SEPARATOR)
      end

      def allowance_tax_type(lines)
        types = lines.map { |item| item.tax_type || :taxable }.uniq
        return types.first if types.one?

        Validation.fail!(:"items.tax_type", "ezPay takes one tax type per allowance (TaxTypeForMixed); issue one for each",
          "ezPay 的折讓單須依課稅別分別開立（TaxTypeForMixed）", "ezPay の折譲は課税区分ごとに発行する必要があります（TaxTypeForMixed）")
      end

      # Splits tax-included line totals into the sale before tax, the rest of
      # each being its tax. The lines are rounded as a running total, so
      # together they come to what the invoice's own sale was rounded to:
      # crediting an invoice in full then undoes it to the dollar, where
      # rounding line by line could credit more tax than was charged.
      def before_tax(totals)
        running = 0
        credited = 0
        totals.map do |total|
          running += total
          sale = Decimal.round(running / GROSS) - credited
          credited += sale
          sale
        end
      end

      def width!(value, limits, field, vendor_field)
        Validation.max_length!(value, value.to_s.ascii_only? ? limits.fetch(:ascii) : limits.fetch(:wide), field, vendor_field)
      end

      def check_limits!(params)
        LIMITS.each { |vendor_field, (field, max)| Validation.max_length!(params[vendor_field], max, field, vendor_field) }
      end

      def validate_item!(item)
        validate_item_text!(item)
        return if item.amount == item.quantity * item.unit_price

        Validation.fail!(:"items.amount", "items.amount (ItemAmt) must equal quantity x unit_price for ezPay (#{item.name})",
          "ezPay 要求 items.amount（ItemAmt）等於 quantity x unit_price（#{item.name}）",
          "ezPay では items.amount（ItemAmt）が quantity x unit_price と一致する必要があります（#{item.name}）")
      end

      def validate_item_text!(item)
        Validation.max_length!(item.name, ITEM_NAME_LIMIT, :"items.name", "ItemName")
        width!(item.unit, UNIT_LIMITS, :"items.unit", "ItemUnit")
        [[item.name, :"items.name", "ItemName"], [item.unit, :"items.unit", "ItemUnit"]].each do |value, field, vendor_field|
          next unless value.include?(SEPARATOR)

          name = Validation.label(field, vendor_field)
          Validation.fail!(field, "#{name} cannot contain #{SEPARATOR.inspect}, which ezPay uses to separate items (got #{value.inspect})",
            "#{name} 不可包含 #{SEPARATOR.inspect}，ezPay 以此字元分隔品項（收到 #{value.inspect}）",
            "#{name} に #{SEPARATOR.inspect} は使用できません。ezPay が品目の区切りに使う文字です（受け取った値: #{value.inspect}）")
        end
      end

      def validate!(invoice)
        invoice.business? ? validate_business!(invoice) : validate_consumer!(invoice)
        validate_zero_rate!(invoice)
      end

      # ezPay hands a business its invoice on paper, or as the notice it
      # emails; carriers and mixed tax types are for consumers only.
      def validate_business!(invoice)
        if invoice.carrier
          Validation.fail!(:carrier, "ezPay cannot save an invoice with a tax ID to a carrier (CarrierType); pass carrier: false",
            "ezPay 有統一編號的發票不可使用載具（CarrierType），請設定 carrier: false",
            "ezPay では、統一編号のある発票をキャリアに保存できません（CarrierType）。carrier: false を指定してください")
        end
        unless invoice.print?
          Validation.fail!(:print, "ezPay needs print: true on an invoice with a tax ID (PrintFlag)",
            "ezPay 有統一編號的發票必須索取紙本（PrintFlag），請設定 print: true",
            "ezPay では、統一編号のある発票に print: true が必要です（PrintFlag）")
        end
        return unless invoice.tax_type == :mixed

        Validation.fail!(:tax_type, "ezPay takes mixed tax types (TaxType 9) on consumer invoices only",
          "ezPay 僅 B2C 發票可使用混合稅率（TaxType 9）", "ezPay で混合税率（TaxType 9）を使えるのは B2C の発票のみです")
      end

      # A consumer invoice goes to exactly one place: a carrier, a charity or paper.
      def validate_consumer!(invoice)
        carrier = invoice.carrier
        if carrier && invoice.donation?
          Validation.fail!(:donation_code, "a donated invoice cannot also be saved to a carrier (LoveCode / CarrierType); pass carrier: false",
            "捐贈的發票不可同時存入載具（LoveCode / CarrierType），請設定 carrier: false",
            "寄付する発票はキャリアに保存できません（LoveCode / CarrierType）。carrier: false を指定してください")
        end
        if carrier && invoice.print?
          Validation.fail!(:print, "a printed invoice cannot use a #{carrier.type.inspect} carrier (PrintFlag / CarrierType); " \
            "pass print: false or carrier: false", "列印的發票不可使用 #{carrier.type.inspect} 載具（PrintFlag / CarrierType），請設定 print: false 或 carrier: false",
            "印刷する発票では #{carrier.type.inspect} キャリアを使用できません（PrintFlag / CarrierType）。print: false または carrier: false を指定してください")
        end
        unless carrier || invoice.donation? || invoice.print?
          Validation.fail!(:print, "an invoice with no carrier and no donation code needs print: true (PrintFlag)",
            "未使用載具也未捐贈的發票必須索取紙本（PrintFlag），請設定 print: true",
            "キャリアも寄付コードもない発票には print: true が必要です（PrintFlag）")
        end
        return unless carrier&.type == :member && invoice.buyer.email.nil?

        # ezPay tells the buyer about the invoice by email and nothing else.
        Validation.fail!(:"buyer.email", "buyer.email (BuyerEmail) is required for ezPay's member carrier",
          "使用 ezPay 電子發票載具時 buyer.email（BuyerEmail）為必填",
          "ezPay の会員キャリアを使う場合、buyer.email（BuyerEmail）は必須です")
      end

      def validate_zero_rate!(invoice)
        zero_rated = invoice.tax_type == :zero_rated || (invoice.tax_type == :mixed && invoice.items.any? { |item| item.tax_type == :zero_rated })
        return if !zero_rated || invoice.customs_clearance

        Validation.fail!(:customs_clearance, "customs_clearance (CustomsClearance) is required for zero-rated sales: :customs or :non_customs",
          "零稅率銷售必須指定 customs_clearance（CustomsClearance）：:customs 或 :non_customs",
          "ゼロ税率の販売では customs_clearance（CustomsClearance）が必須です。:customs または :non_customs を指定してください")
      end
    end
  end
end
