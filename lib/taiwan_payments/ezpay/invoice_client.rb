# frozen_string_literal: true

module TaiwanPayments
  module EzPay
    # Client for ezPay's e-invoice platform (ezPay 電子發票加值服務平台):
    # issuing now or later, voiding, credit notes, lookups, and the mobile
    # barcode and donation code checks.
    #
    # @note Experimental. Built from ezPay's manuals (EZP_INVI_1.2.2 and
    #   EZP_BDV_1.0.1) and proven against the sample values printed in them,
    #   but not yet run against ezPay's test environment.
    #
    # @example
    #   client = TaiwanPayments::EzPay::InvoiceClient.new(merchant_id: "3...", hash_key: "...", hash_iv: "...", env: :sandbox)
    #   invoice = TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"},
    #     items: [{name: "Oolong tea", quantity: 2, unit_price: 500}])
    #   client.issue(invoice).invoice_no # => "AB12345678"
    class InvoiceClient
      PROVIDER = "ezPay"
      HOSTS = {sandbox: "https://cinv.ezpay.com.tw", production: "https://inv.ezpay.com.tw"}.freeze
      # Path and Version of each API. ezPay versions them one by one; these
      # are the manuals' current values.
      APIS = {
        issue: ["/Api/invoice_issue", "1.5"],
        trigger: ["/Api/invoice_touch_issue", "1.0"],
        void: ["/Api/invoice_invalid", "1.0"],
        allowance: ["/Api/allowance_issue", "1.3"],
        settle_allowance: ["/Api/allowance_touch_issue", "1.0"],
        void_allowance: ["/Api/allowanceInvalid", "1.0"],
        find: ["/Api/invoice_search", "1.3"],
        check_mobile_barcode: ["/Api_inv_application/checkBarCode", "1.0"],
        check_donation_code: ["/Api_inv_application/checkLoveCode", "1.0"]
      }.freeze
      SUCCESS = "SUCCESS"
      NOT_FOUND = "INV20006"
      CONFIRM = "C"
      CANCEL = "D"

      attr_reader :credentials, :env

      # ezPay has no shared test merchant, so there is no `.sandbox` shortcut:
      # register a test merchant and pass its keys with `env: :sandbox`.
      #
      # @param env [Symbol] :sandbox or :production. Required, so that going
      #   live is always a deliberate choice.
      def initialize(merchant_id:, hash_key:, hash_iv:, env:, http: HttpClient.new)
        @credentials = Credentials.new(merchant_id: merchant_id, hash_key: hash_key, hash_iv: hash_iv)
        @env = Environment.normalize(env)
        @http = http
        validate_key_sizes!
        freeze
      end

      # Issues an invoice immediately (開立發票).
      #
      # @param invoice [Invoice]
      # @param extra [Hash] raw ezPay fields to add or override, for options
      #   this gem does not model (for example "KioskPrintFlag" => "1")
      # @return [InvoiceResult]
      # @raise [ValidationError] the invoice breaks an ezPay rule
      # @raise [ApiError] ezPay refused it, for example a reused order number
      # @raise [SignatureError] the answer does not carry ezPay's CheckCode.
      #   The invoice may exist all the same: look it up with {#find}.
      def issue(invoice, extra: {})
        invoice_result(signed(call(:issue, InvoiceMapper.issue(invoice, extra: extra))))
      end

      # Hands an invoice to ezPay to issue later, for example when a return
      # period ends or the goods ship. Pass `on:` or `days:` to have ezPay
      # issue it by itself on that day (預約自動開立); pass neither to hold
      # it until {#trigger} is called (等待觸發開立).
      #
      # @param on [Date, Time, String, nil] the day to issue it
      # @param days [Integer, nil] issue it this many days from today instead
      # @return [ScheduledInvoice] keep its `reference`, which {#trigger} needs
      def schedule(invoice, on: nil, days: nil, extra: {})
        raise ArgumentError, "pass on: or days:, not both" if on && days

        on = Time.now + (days * 86_400) if days
        fields = signed(call(:issue, InvoiceMapper.issue(invoice, hold: true, issue_on: on, extra: extra)))
        ScheduledInvoice.new(reference: fields["InvoiceTransNo"], raw: fields.freeze)
      end

      # Issues an invoice held by {#schedule} now (觸發開立發票).
      #
      # @param reference [String] ScheduledInvoice#reference (InvoiceTransNo)
      # @param order_no [String] the order number the invoice was scheduled with
      # @param amount [Integer] its total
      # @return [InvoiceResult]
      def trigger(reference, order_no:, amount:)
        params = {
          "TransNum" => "",
          "InvoiceTransNo" => Validation.present!(reference, :reference, "InvoiceTransNo").to_s,
          "MerchantOrderNo" => InvoiceMapper.order_no!(order_no),
          "TotalAmt" => Money.twd!(amount, :amount, "TotalAmt")
        }
        invoice_result(signed(call(:trigger, params)))
      end

      # Voids an invoice (作廢發票). ezPay allows it until the 14th of the odd
      # month after the invoice's two-month period, and only once the invoice
      # has been uploaded to the Ministry of Finance, which happens the
      # morning after it is issued. After that, issue an allowance instead.
      #
      # @param reason [String] up to 6 Chinese or 20 English characters
      # @return [true]
      def void(invoice_no:, reason:)
        call(:void, {"InvoiceNumber" => InvoiceMapper.invoice_no!(invoice_no), "InvalidReason" => InvoiceMapper.reason!(reason)})
        true
      end

      # Issues a credit note (折讓) against an invoice, for a partial refund
      # or a return after the time for voiding has passed.
      #
      # @param order_no [String] the order number the invoice was issued with
      # @param items [Array<Invoice::Item, Hash>] what is being credited,
      #   priced tax-included like the invoice's own items
      # @param email [String, nil] where ezPay sends the allowance notice
      # @param confirm [Boolean] false leaves the allowance unconfirmed, for
      #   when the buyer has to agree first. Nothing is reported to the
      #   Ministry of Finance until {#confirm_allowance}.
      # @return [AllowanceResult]
      def allowance(invoice_no:, order_no:, items:, email: nil, confirm: true, extra: {})
        params = InvoiceMapper.allowance(invoice_no: invoice_no, order_no: order_no, items: items, email: email,
          confirm: confirm, extra: extra)
        fields = call(:allowance, params)
        # ezPay's own sample response leaves the invoice number out.
        AllowanceResult.new(allowance_no: fields["AllowanceNo"], invoice_no: fields["InvoiceNumber"] || params["InvoiceNo"],
          issued_at: nil, remaining_amount: fields["RemainAmt"]&.to_i, raw: fields.freeze)
      end

      # Confirms an allowance issued with `confirm: false` (確認折讓).
      #
      # @param amount [Integer] the allowance's total
      # @return [true]
      def confirm_allowance(allowance_no:, order_no:, amount:)
        settle_allowance(CONFIRM, allowance_no, order_no, amount)
      end

      # Withdraws an allowance that has not been confirmed (取消折讓). A
      # confirmed one has to be voided with {#void_allowance}.
      #
      # @return [true]
      def cancel_allowance(allowance_no:, order_no:, amount:)
        settle_allowance(CANCEL, allowance_no, order_no, amount)
      end

      # Voids a confirmed credit note (作廢折讓).
      #
      # @param reason [String] up to 6 Chinese or 20 English characters
      # @return [true]
      def void_allowance(allowance_no:, reason:)
        call(:void_allowance, {"AllowanceNo" => Validation.present!(allowance_no, :allowance_no, "AllowanceNo").to_s,
                               "InvalidReason" => InvoiceMapper.reason!(reason)})
        true
      end

      # Looks up an invoice, by your order number plus its total, or by
      # invoice number plus the random number printed on it. ezPay asks for
      # the second value of each pair so that neither number alone is enough
      # to read somebody's invoice.
      #
      # @return [InvoiceRecord, nil] nil when ezPay has no such invoice
      # @raise [SignatureError] the answer does not carry ezPay's CheckCode
      def find(order_no: nil, amount: nil, invoice_no: nil, random_number: nil)
        query =
          if order_no && amount
            {"SearchType" => "1", "MerchantOrderNo" => order_no.to_s, "TotalAmt" => Money.twd!(amount, :amount, "TotalAmt")}
          elsif invoice_no && random_number
            {"SearchType" => "0", "InvoiceNumber" => InvoiceMapper.invoice_no!(invoice_no), "RandomNum" => random_number.to_s}
          else
            raise ArgumentError, "pass order_no: with amount:, or invoice_no: with random_number:"
          end
        fields = call(:find, query, accept: [SUCCESS, NOT_FOUND])
        return nil if fields["Status"] == NOT_FOUND

        InvoiceMapper.record(signed(fields))
      end

      # Asks whether a donation code (捐贈碼) belongs to a registered charity.
      # A malformed code is answered locally. ezPay's test environment does
      # not ask the Ministry of Finance, so its answers there mean nothing.
      #
      # @raise [ApiError] the Ministry of Finance lookup is unavailable
      def donation_code_valid?(code)
        return false unless Invoice::DONATION_CODE.match?(code.to_s)

        check(:check_donation_code, "LoveCode", code)
      end

      # Asks whether a mobile barcode carrier (手機條碼) is registered with the
      # Ministry of Finance. A malformed barcode is answered locally. As with
      # donation codes, only production gives a real answer. ezPay does not
      # check a carrier when it issues an invoice, so this is the one chance
      # to catch a mistyped barcode.
      #
      # @raise [ApiError] the Ministry of Finance lookup is unavailable
      def mobile_barcode_valid?(number)
        return false unless Invoice::Carrier::FORMATS.fetch(:mobile_barcode).match?(number.to_s)

        check(:check_mobile_barcode, "CellphoneBarcode", number)
      end

      def inspect
        "#<#{self.class.name} merchant_id=#{credentials.merchant_id.inspect} env=#{env.inspect}>"
      end

      private

      # AES-256 needs a key of exactly 32 bytes and an IV of 16. Checking at
      # construction replaces an opaque OpenSSL error on the first request.
      def validate_key_sizes!
        {hash_key: [credentials.hash_key, AesCipher::KEY_BYTES], hash_iv: [credentials.hash_iv, AesCipher::IV_BYTES]}.each do |name, (value, size)|
          next if value.bytesize == size

          raise ConfigurationError.new("#{name} must be #{size} characters for ezPay (got #{value.bytesize})",
            zh: "ezPay 的 #{name} 必須為 #{size} 個字元（目前 #{value.bytesize}）",
            ja: "ezPay の #{name} は #{size} 文字である必要があります（現在 #{value.bytesize} 文字）")
        end
      end

      def keys
        {hash_key: credentials.hash_key, hash_iv: credentials.hash_iv}
      end

      def settle_allowance(status, allowance_no, order_no, amount)
        call(:settle_allowance, {
          "AllowanceStatus" => status,
          "AllowanceNo" => Validation.present!(allowance_no, :allowance_no, "AllowanceNo").to_s,
          "MerchantOrderNo" => InvoiceMapper.order_no!(order_no),
          "TotalAmt" => Money.twd!(amount, :amount, "TotalAmt")
        })
        true
      end

      def invoice_result(fields)
        InvoiceResult.new(invoice_no: fields["InvoiceNumber"], issued_at: TaipeiTime.parse(fields["CreateTime"]),
          random_number: fields["RandomNum"], raw: fields.freeze)
      end

      # @return [Hash] Status and Message, with the fields of Result beside them
      def call(api, params, accept: [SUCCESS])
        path, version = APIS.fetch(api)
        params = {"RespondType" => "JSON", "Version" => version, "TimeStamp" => Time.now.to_i}.merge(params).transform_values(&:to_s)
        body = {"MerchantID_" => credentials.merchant_id, "PostData_" => AesCipher.encrypt(params, **keys)}
        succeed!(unpack(post(path, body, params, api)), accept)
      end

      # The two checks wrap their request differently from the invoice APIs:
      # Version and RespondType travel in the clear, a CheckValue signs the
      # ciphertext, and the answer comes back encrypted and signed in turn.
      def check(api, field, value)
        path, version = APIS.fetch(api)
        params = {"TimeStamp" => Time.now.to_i.to_s, field => value.to_s}
        post_data = AesCipher.encrypt(params, **keys)
        body = {"MerchantID_" => credentials.merchant_id, "Version" => version, "RespondType" => "JSON",
                "PostData_" => post_data, "CheckValue" => Signature.check_value(post_data, **keys)}
        fields = succeed!(post(path, body, params, api), [SUCCESS])
        unless Signature.matches?(Signature.result_check_code(fields["Result"], **keys), fields["CheckCode"])
          raise signature_error
        end

        PhpCompat.parse_query(AesCipher.decrypt(fields["Result"], **keys))["IsExist"] == "Y"
      end

      # @param params [Hash] the request before encryption, for instrumentation
      # @return [Hash] ezPay's JSON
      def post(path, body, params, operation)
        response = @http.post_form("#{HOSTS.fetch(env)}#{path}", body, log: {provider: PROVIDER, operation: operation.to_s, params: params})
        fields = parse(response.body)
        return fields if fields.is_a?(Hash) && fields.key?("Status")

        raise HttpError.new("unexpected response from ezPay (HTTP #{response.status})", status: response.status,
          body: response.body, zh: "ezPay 回應格式不符預期（HTTP #{response.status}）",
          ja: "ezPay から想定外のレスポンスが返されました（HTTP #{response.status}）")
      end

      def parse(text)
        JSON.parse(text)
      rescue JSON::ParserError
        nil
      end

      # Result is a JSON document inside a string. On a failure it is empty.
      def unpack(fields)
        result = fields["Result"]
        result = parse(result) if result.is_a?(String)
        fields.except("Result").merge(result.is_a?(Hash) ? result : {})
      end

      def succeed!(fields, accepted)
        return fields if accepted.include?(fields["Status"])

        code = fields["Status"]
        raise ApiError.new(code: code, provider: PROVIDER, vendor_message: fields["Message"],
          translation: ErrorCodes.translate(:ezpay_invoice, code), translation_ja: ErrorCodes.translate(:ezpay_invoice, code, :ja), raw: fields)
      end

      # ezPay signs an invoice's five identifying fields in every answer
      # that describes one. Its answers about voiding and allowances carry a
      # CheckCode too, but the manual gives no formula for it and none of
      # those answers holds the five fields, so they are taken as they come.
      def signed(fields)
        return fields if Signature.matches?(Signature.check_code(fields, **keys), fields["CheckCode"])

        raise signature_error
      end

      def signature_error
        SignatureError.new("ezPay response failed CheckCode verification",
          zh: "ezPay 回應的 CheckCode 驗證失敗", ja: "ezPay のレスポンスの CheckCode 検証に失敗しました")
      end
    end
  end
end
