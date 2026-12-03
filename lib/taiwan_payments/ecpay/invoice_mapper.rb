# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Translates between the provider-neutral invoice model and ECPay's B2C
    # e-invoice fields. ECPay's own rules are checked here so that a mistake
    # reads as a sentence instead of a numeric RtnCode from the API.
    # Reference: https://developers.ecpay.com.tw/7896/
    module InvoiceMapper
      TAX_TYPES = {taxable: "1", zero_rated: "2", exempt: "3", mixed: "9"}.freeze
      CARRIER_TYPES = {member: "1", citizen_certificate: "2", mobile_barcode: "3"}.freeze
      CUSTOMS_CLEARANCE = {non_customs: "1", customs: "2"}.freeze
      ZERO_TAX_RATE_REASONS = ("71".."79").to_a.freeze
      INVOICE_NO = /\A[A-Z]{2}\d{8}\z/
      # A B2C invoice has no tax ID; ECPay reports that as ten zeros.
      NO_TAX_ID = /\A0*\z/

      # vendor field => [our name for it, maximum characters]
      LIMITS = {
        "RelateNumber" => [:order_no, 50],
        "CustomerID" => [:"buyer.customer_id", 20],
        "CustomerName" => [:"buyer.name", 60],
        "CustomerAddr" => [:"buyer.address", 100],
        "CustomerPhone" => [:"buyer.phone", 20],
        "CustomerEmail" => [:"buyer.email", 80],
        "InvoiceRemark" => [:remark, 200]
      }.freeze
      ITEM_LIMITS = {
        "ItemName" => [:"items.name", 500],
        "ItemWord" => [:"items.unit", 6],
        "ItemRemark" => [:"items.remark", 120]
      }.freeze
      REASON_LIMIT = 20

      module_function

      # @return [Hash] the `Data` payload for /B2CInvoice/Issue
      def issue(invoice, extra: {})
        validate!(invoice)
        buyer = invoice.buyer
        carrier = invoice.carrier
        params = {
          "RelateNumber" => invoice.order_no,
          "CustomerID" => buyer.customer_id.to_s,
          "CustomerIdentifier" => buyer.tax_id.to_s,
          "CustomerName" => buyer.name.to_s,
          "CustomerAddr" => buyer.address.to_s,
          "CustomerPhone" => buyer.phone.to_s,
          "CustomerEmail" => buyer.email.to_s,
          "ClearanceMark" => CUSTOMS_CLEARANCE.fetch(invoice.customs_clearance, ""),
          "Print" => flag(invoice.print?),
          "Donation" => flag(invoice.donation?),
          "LoveCode" => invoice.donation_code.to_s,
          "CarrierType" => carrier ? CARRIER_TYPES.fetch(carrier.type) : "",
          # The member carrier is keyed by the buyer's contact details, and
          # ECPay rejects a number alongside it.
          "CarrierNum" => (carrier && carrier.type != :member) ? carrier.number.to_s : "",
          "TaxType" => TAX_TYPES.fetch(invoice.tax_type),
          "SalesAmount" => invoice.total,
          "InvoiceRemark" => invoice.remark.to_s,
          "Items" => items(invoice.items, TAX_TYPES[invoice.tax_type], remark: true),
          "InvType" => "07",
          "vat" => "1"
        }
        params["ZeroTaxRateReason"] = invoice.zero_tax_rate_reason if invoice.zero_tax_rate_reason
        check_limits!(params, LIMITS)
        params.merge(extra.transform_keys(&:to_s))
      end

      # @return [Hash] the `Data` payload for /B2CInvoice/Allowance
      def allowance(invoice_no:, issued_on:, items:, email: nil, phone: nil, buyer_name: nil, extra: {})
        lines = (items.is_a?(Hash) ? [items] : Array(items)).map { |item| Invoice::Item.coerce(item) }
        Validation.fail!(:items, "items must contain at least one item", "items 至少需要一個品項", "items には少なくとも 1 つの品目が必要です") if lines.empty?

        {
          "InvoiceNo" => invoice_no!(invoice_no),
          "InvoiceDate" => invoice_date(issued_on),
          "AllowanceNotify" => allowance_notify(email, phone),
          "CustomerName" => buyer_name.to_s,
          "NotifyMail" => email.to_s,
          "NotifyPhone" => phone.to_s,
          "AllowanceAmount" => Decimal.round(lines.sum(0r, &:amount)),
          "Items" => items(lines, TAX_TYPES[:taxable], remark: false)
        }.merge(extra.transform_keys(&:to_s))
      end

      # @return [InvoiceRecord] built from a /B2CInvoice/GetIssue response
      def record(data)
        tax_id = data["IIS_Identifier"].to_s
        InvoiceRecord.new(
          invoice_no: data["IIS_Number"],
          order_no: data["IIS_Relate_Number"],
          total: data["IIS_Sales_Amount"],
          tax_amount: data["IIS_Tax_Amount"],
          issued_at: TaipeiTime.parse(data["IIS_Create_Date"]),
          random_number: data["IIS_Random_Number"],
          buyer: Invoice::Buyer.new(name: data["IIS_Customer_Name"], email: data["IIS_Customer_Email"],
            phone: data["IIS_Customer_Phone"], address: data["IIS_Customer_Addr"],
            tax_id: NO_TAX_ID.match?(tax_id) ? nil : tax_id, customer_id: data["IIS_Customer_ID"]),
          carrier_type: CARRIER_TYPES.key(data["IIS_Carrier_Type"].to_s),
          carrier_number: blank_to_nil(data["IIS_Carrier_Num"]),
          # ECPay reports "0" when the invoice was not donated.
          donation_code: (data["IIS_Love_Code"].to_s == "0") ? nil : blank_to_nil(data["IIS_Love_Code"]),
          voided: data["IIS_Invalid_Status"].to_s == "1",
          uploaded: data["IIS_Upload_Status"].to_s == "1",
          printed: data["IIS_Print_Flag"].to_s == "1",
          remaining_allowance_amount: data["IIS_Remain_Allowance_Amt"],
          raw: data.freeze
        )
      end

      def invoice_no!(value)
        Validation.format!(value, INVOICE_NO, :invoice_no, "InvoiceNo",
          "must be 2 capital letters followed by 8 digits", "必須為 2 碼大寫英文加 8 碼數字",
          "大文字の英字 2 文字に続けて数字 8 桁である必要があります").to_s
      end

      # ECPay looks an invoice up by number and the day it was issued.
      def invoice_date(value)
        TaipeiTime.date(Validation.present!(value, :issued_on, "InvoiceDate"))
      end

      def reason!(value)
        Validation.present!(value, :reason, "Reason")
        Validation.max_length!(value, REASON_LIMIT, :reason, "Reason").to_s
      end

      def flag(value) = value ? "1" : "0"

      def blank_to_nil(value)
        text = value.to_s
        text.empty? ? nil : text
      end

      def items(lines, default_tax_type, remark:)
        lines.each_with_index.map do |item, index|
          line = {
            "ItemSeq" => index + 1,
            "ItemName" => item.name,
            "ItemCount" => Decimal.to_number(item.quantity),
            "ItemWord" => item.unit,
            "ItemPrice" => Decimal.to_number(item.unit_price),
            "ItemTaxType" => item.tax_type ? TAX_TYPES.fetch(item.tax_type) : default_tax_type,
            "ItemAmount" => Decimal.to_number(item.amount)
          }
          line["ItemRemark"] = item.remark.to_s if remark
          check_limits!(line, ITEM_LIMITS)
        end
      end

      def allowance_notify(email, phone)
        if email && phone then "A"
        elsif email then "E"
        elsif phone then "S"
        else "N"
        end
      end

      def check_limits!(params, limits)
        limits.each do |vendor_field, (field, max)|
          Validation.max_length!(params[vendor_field], max, field, vendor_field) if params.key?(vendor_field)
        end
        params
      end

      def validate!(invoice)
        validate_contact!(invoice.buyer)
        validate_delivery!(invoice)
        validate_zero_rate!(invoice)
      end

      def validate_contact!(buyer)
        if buyer.email.nil? && buyer.phone.nil?
          Validation.fail!(:buyer, "buyer needs an email or a phone number (CustomerEmail / CustomerPhone)",
            "買受人的電子信箱與手機號碼不可同時為空白（CustomerEmail / CustomerPhone）",
            "buyer にはメールアドレスか電話番号のどちらかが必要です（CustomerEmail / CustomerPhone）")
        end
        return unless buyer.phone

        Validation.format!(buyer.phone, /\A\d+\z/, :"buyer.phone", "CustomerPhone", "must contain digits only", "只能包含數字",
          "数字のみである必要があります")
      end

      # How the buyer receives the invoice: on paper, in a carrier, or (for a
      # donated invoice) not at all.
      def validate_delivery!(invoice)
        carrier = invoice.carrier
        if invoice.business? && carrier.nil? && !invoice.print?
          Validation.fail!(:carrier, "an invoice with a tax ID needs a carrier or print: true (CarrierType / Print)",
            "有統一編號的發票須選擇載具或索取紙本（CarrierType / Print）",
            "統一編号のある発票には、キャリア（carrier）か print: true のどちらかが必要です（CarrierType / Print）")
        end
        return unless invoice.print?

        # Only a business invoice saved to a mobile barcode may also be printed.
        if carrier && !(invoice.business? && carrier.type == :mobile_barcode)
          Validation.fail!(:print, "a printed invoice cannot use a #{carrier.type.inspect} carrier (Print / CarrierType); " \
            "pass print: false or carrier: false", "列印的發票不可使用 #{carrier.type.inspect} 載具（Print / CarrierType），請設定 print: false 或 carrier: false",
            "印刷する発票では #{carrier.type.inspect} キャリアを使用できません（Print / CarrierType）。print: false または carrier: false を指定してください")
        end
        {name: "CustomerName", address: "CustomerAddr"}.each do |attribute, vendor_field|
          next if invoice.buyer.public_send(attribute)

          Validation.fail!(:"buyer.#{attribute}", "buyer.#{attribute} (#{vendor_field}) is required for a printed invoice",
            "列印發票時 buyer.#{attribute}（#{vendor_field}）為必填",
            "印刷する発票では buyer.#{attribute}（#{vendor_field}）が必須です")
        end
      end

      def validate_zero_rate!(invoice)
        return unless invoice.tax_type == :zero_rated || invoice.items.any? { |item| item.tax_type == :zero_rated }

        if invoice.customs_clearance.nil?
          Validation.fail!(:customs_clearance, "customs_clearance (ClearanceMark) is required for zero-rated sales: :customs or :non_customs",
            "零稅率銷售必須指定 customs_clearance（ClearanceMark）：:customs 或 :non_customs",
            "ゼロ税率の販売では customs_clearance（ClearanceMark）が必須です。:customs または :non_customs を指定してください")
        end
        Validation.one_of!(invoice.zero_tax_rate_reason, ZERO_TAX_RATE_REASONS, :zero_tax_rate_reason, "ZeroTaxRateReason")
      end
    end
  end
end
