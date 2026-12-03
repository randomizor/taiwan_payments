# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Client for ECPay's B2C e-invoice product (電子發票). It covers consumer
    # invoices and invoices carrying a buyer tax ID, which is what an online
    # shop issues.
    #
    # ECPay gives the e-invoice product its own merchant keys. The keys from
    # the payment product will not work here.
    #
    # @example
    #   client = TaiwanPayments::ECPay::InvoiceClient.sandbox
    #   invoice = TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"},
    #     items: [{name: "Oolong tea", quantity: 2, unit_price: 500}])
    #   client.issue(invoice).invoice_no # => "AB12345678"
    class InvoiceClient
      PROVIDER = "ECPay"
      HOSTS = {sandbox: "https://einvoice-stage.ecpay.com.tw", production: "https://einvoice.ecpay.com.tw"}.freeze
      # ECPay's shared public test merchant for e-invoices.
      SANDBOX_CREDENTIALS = {merchant_id: "2000132", hash_key: "ejCk326UnaZWKisg", hash_iv: "q9jcZX8Ib9LM8wYk"}.freeze
      SUCCESS = %w[1].freeze
      NOT_FOUND = "2"
      # TriggerIssue reports success with its own pair of codes: issued now,
      # or accepted and due after the delay set when it was scheduled.
      TRIGGERED = %w[4000003 4000004].freeze
      TRANSPORT_OK = "1"
      SCHEDULE_DAYS = (1..15)

      attr_reader :credentials, :env, :platform_id

      # @param env [Symbol] :sandbox or :production. Required, so that going
      #   live is always a deliberate choice.
      # @param platform_id [String, nil] only for platform merchants (特約合作平台商)
      def initialize(merchant_id:, hash_key:, hash_iv:, env:, platform_id: nil, http: HttpClient.new)
        @credentials = Credentials.new(merchant_id: merchant_id, hash_key: hash_key, hash_iv: hash_iv)
        @env = Environment.normalize(env)
        @platform_id = platform_id
        @http = http
        validate_key_sizes!
        freeze
      end

      # A client for ECPay's shared public test merchant. Nothing to sign up for.
      def self.sandbox(**options)
        new(**SANDBOX_CREDENTIALS, env: :sandbox, **options)
      end

      # Issues an invoice immediately (開立發票).
      #
      # @param invoice [Invoice]
      # @param extra [Hash] raw ECPay fields to add or override, for options
      #   this gem does not model (for example "InvType" => "08")
      # @return [InvoiceResult]
      # @raise [ValidationError] the invoice breaks an ECPay rule
      # @raise [ApiError] ECPay refused it, for example a reused order number
      def issue(invoice, extra: {})
        data = succeed!(call("/B2CInvoice/Issue", InvoiceMapper.issue(invoice, extra: extra), "issue"))
        InvoiceResult.new(invoice_no: data["InvoiceNo"], issued_at: TaipeiTime.parse(data["InvoiceDate"]),
          random_number: data["RandomNumber"], raw: data.freeze)
      end

      # Hands an invoice to ECPay to issue later (延遲開立), for example when
      # a return period ends or the goods ship.
      #
      # @param days [Integer, nil] issue automatically after this many days
      #   (1 to 15). nil holds the invoice until {#trigger} is called.
      # @param reference [String] your handle for the pending invoice (Tsr)
      # @param notify_url [String, nil] ECPay POSTs here once the invoice exists
      # @return [ScheduledInvoice]
      def schedule(invoice, days: nil, reference: invoice.order_no, notify_url: nil, extra: {})
        params = InvoiceMapper.issue(invoice).merge(
          "DelayFlag" => days.nil? ? "2" : "1",
          "DelayDay" => days.nil? ? 0 : Validation.one_of!(days, SCHEDULE_DAYS, :days, "DelayDay"),
          "Tsr" => Validation.max_length!(Validation.present!(reference, :reference, "Tsr"), 30, :reference, "Tsr").to_s,
          "PayType" => "2",
          "PayAct" => "ECPAY"
        )
        params["NotifyURL"] = Validation.http_url!(notify_url, :notify_url, "NotifyURL") if notify_url
        data = succeed!(call("/B2CInvoice/DelayIssue", params.merge(extra.transform_keys(&:to_s)), "schedule"))
        ScheduledInvoice.new(reference: data["OrderNumber"], raw: data.freeze)
      end

      # Releases an invoice held by {#schedule}. ECPay does not return the
      # invoice number here; fetch it with {#find} or receive it at notify_url.
      #
      # @return [true]
      def trigger(reference)
        params = {"Tsr" => Validation.present!(reference, :reference, "Tsr").to_s, "PayType" => "2"}
        succeed!(call("/B2CInvoice/TriggerIssue", params, "trigger"), ok: TRIGGERED)
        true
      end

      # Voids an invoice (作廢發票). Only possible within the same two-month
      # tax period; after that, issue an allowance instead.
      #
      # @param issued_on [Time, Date, String] the day the invoice was issued
      # @param reason [String] up to 20 characters
      # @return [true]
      def void(invoice_no:, issued_on:, reason:)
        params = {"InvoiceNo" => InvoiceMapper.invoice_no!(invoice_no), "InvoiceDate" => InvoiceMapper.invoice_date(issued_on),
                  "Reason" => InvoiceMapper.reason!(reason)}
        succeed!(call("/B2CInvoice/Invalid", params, "void"))
        true
      end

      # Issues a credit note (折讓) against an invoice, for a partial refund
      # or a return after the tax period has closed.
      #
      # @param items [Array<Invoice::Item, Hash>] what is being credited
      # @param email [String, nil] where ECPay sends the allowance notice
      # @param phone [String, nil] ditto, by SMS
      # @return [AllowanceResult]
      def allowance(invoice_no:, issued_on:, items:, email: nil, phone: nil, buyer_name: nil, extra: {})
        params = InvoiceMapper.allowance(invoice_no: invoice_no, issued_on: issued_on, items: items, email: email,
          phone: phone, buyer_name: buyer_name, extra: extra)
        data = succeed!(call("/B2CInvoice/Allowance", params, "allowance"))
        AllowanceResult.new(allowance_no: data["IA_Allow_No"], invoice_no: data["IA_Invoice_No"],
          issued_at: TaipeiTime.parse(data["IA_Date"]), remaining_amount: data["IA_Remain_Allowance_Amt"], raw: data.freeze)
      end

      # Voids a credit note (作廢折讓).
      #
      # @return [true]
      def void_allowance(invoice_no:, allowance_no:, reason:)
        params = {"InvoiceNo" => InvoiceMapper.invoice_no!(invoice_no),
                  "AllowanceNo" => Validation.present!(allowance_no, :allowance_no, "AllowanceNo").to_s,
                  "Reason" => InvoiceMapper.reason!(reason)}
        succeed!(call("/B2CInvoice/AllowanceInvalid", params, "void_allowance"))
        true
      end

      # Looks up an issued invoice, by your order number or by invoice number
      # plus the day it was issued.
      #
      # @return [InvoiceRecord, nil] nil when ECPay has no such invoice
      def find(order_no: nil, invoice_no: nil, issued_on: nil)
        query =
          if order_no
            {"RelateNumber" => order_no.to_s}
          elsif invoice_no && issued_on
            {"InvoiceNo" => InvoiceMapper.invoice_no!(invoice_no), "InvoiceDate" => InvoiceMapper.invoice_date(issued_on)}
          else
            raise ArgumentError, "pass order_no:, or invoice_no: together with issued_on:"
          end
        data = call("/B2CInvoice/GetIssue", query, "find")
        return nil if data["RtnCode"].to_s == NOT_FOUND

        InvoiceMapper.record(succeed!(data))
      end

      # A link to ECPay's printable page for an invoice. ECPay only has one
      # for invoices issued with print enabled; the link expires, so fetch it
      # when the buyer asks instead of storing it.
      #
      # @return [String] URL
      def print_url(invoice_no:, issued_on:, extra: {})
        params = {"InvoiceNo" => InvoiceMapper.invoice_no!(invoice_no), "InvoiceDate" => InvoiceMapper.invoice_date(issued_on),
                  "PrintStyle" => 1, "IsShowingDetail" => 1}
        succeed!(call("/B2CInvoice/InvoicePrint", params.merge(extra.transform_keys(&:to_s)), "print_url"))["InvoiceHtml"]
      end

      # Asks whether a donation code (捐贈碼) belongs to a registered charity.
      # A malformed code is answered locally. ECPay's stage environment says
      # yes to every well-formed code.
      #
      # @raise [ApiError] the Ministry of Finance lookup is unavailable
      def donation_code_valid?(code)
        return false unless Invoice::DONATION_CODE.match?(code.to_s)

        succeed!(call("/B2CInvoice/CheckLoveCode", {"LoveCode" => code.to_s}, "check_donation_code"))["IsExist"] == "Y"
      end

      # Asks whether a mobile barcode carrier (手機條碼) is registered with the
      # Ministry of Finance. A malformed barcode is answered locally. As with
      # donation codes, the stage environment says yes to every well-formed one.
      #
      # @raise [ApiError] the Ministry of Finance lookup is unavailable
      def mobile_barcode_valid?(number)
        return false unless Invoice::Carrier::FORMATS.fetch(:mobile_barcode).match?(number.to_s)

        succeed!(call("/B2CInvoice/CheckBarcode", {"BarCode" => number.to_s}, "check_mobile_barcode"))["IsExist"] == "Y"
      end

      def inspect
        "#<#{self.class.name} merchant_id=#{credentials.merchant_id.inspect} env=#{env.inspect}>"
      end

      private

      # AES-128 needs exactly 16 bytes for each. Checking at construction
      # replaces an opaque OpenSSL error on the first request.
      def validate_key_sizes!
        {hash_key: credentials.hash_key, hash_iv: credentials.hash_iv}.each do |name, value|
          next if value.bytesize == AesCipher::KEY_BYTES

          raise ConfigurationError.new("#{name} must be #{AesCipher::KEY_BYTES} characters for ECPay e-invoices (got #{value.bytesize})",
            zh: "綠界電子發票的 #{name} 必須為 #{AesCipher::KEY_BYTES} 個字元（目前 #{value.bytesize}）",
            ja: "ECPay 電子発票の #{name} は #{AesCipher::KEY_BYTES} 文字である必要があります（現在 #{value.bytesize} 文字）")
        end
      end

      def keys
        {hash_key: credentials.hash_key, hash_iv: credentials.hash_iv}
      end

      # @return [Hash] the decrypted `Data` of the response
      def call(path, params, operation)
        data = {"MerchantID" => credentials.merchant_id}.merge(params)
        envelope = {"MerchantID" => credentials.merchant_id, "RqHeader" => {"Timestamp" => Time.now.to_i},
                    "Data" => AesCipher.encrypt(data, **keys)}
        envelope = {"PlatformID" => platform_id.to_s}.merge(envelope) if platform_id

        response = @http.post_json("#{HOSTS.fetch(env)}#{path}", envelope,
          log: {provider: PROVIDER, operation: operation, params: data})
        body = parse_envelope(response)
        # TransCode covers the envelope: bad keys or a stale timestamp. ECPay
        # sends these with HTTP 500 and no Data.
        unless body["TransCode"].to_s == TRANSPORT_OK
          raise api_error("T#{body["TransCode"]}", body["TransMsg"], body)
        end

        AesCipher.decrypt(body["Data"], **keys)
      end

      def parse_envelope(response)
        body = JSON.parse(response.body)
        return body if body.is_a?(Hash) && body.key?("TransCode")

        raise unexpected_response(response)
      rescue JSON::ParserError
        raise unexpected_response(response)
      end

      def succeed!(data, ok: SUCCESS)
        return data if ok.include?(data["RtnCode"].to_s)

        raise api_error(data["RtnCode"], data["RtnMsg"], data)
      end

      def api_error(code, vendor_message, raw)
        ApiError.new(code: code, provider: PROVIDER, vendor_message: vendor_message,
          translation: ErrorCodes.translate(:ecpay_invoice, code), translation_ja: ErrorCodes.translate(:ecpay_invoice, code, :ja), raw: raw)
      end

      def unexpected_response(response)
        HttpError.new("unexpected response from ECPay e-invoice (HTTP #{response.status})", status: response.status,
          body: response.body, zh: "綠界電子發票回應格式不符預期（HTTP #{response.status}）",
          ja: "ECPay 電子発票から想定外のレスポンスが返されました（HTTP #{response.status}）")
      end
    end
  end
end
