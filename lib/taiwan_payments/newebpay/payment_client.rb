# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Client for NewebPay's hosted payment page (MPG, 幕前支付) and the APIs
    # around it: query, credit card capture and refund, e-wallet refund.
    #
    # @note Experimental. Built from NewebPay's manual (NDNF-1.2.6) and proven
    #   against the sample values printed in it, but not yet run against
    #   NewebPay's test environment.
    #
    # @example
    #   client = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS...", hash_key: "...", hash_iv: "...", env: :sandbox)
    #   form = client.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
    #     notify_url: "https://shop.example/webhooks/newebpay")
    class PaymentClient
      PROVIDER = "NewebPay"
      HOSTS = {sandbox: "https://ccore.newebpay.com", production: "https://core.newebpay.com"}.freeze
      QUERY_PATH = "/API/QueryTradeInfo"
      CANCEL_PATH = "/API/CreditCard/Cancel"
      CLOSE_PATH = "/API/CreditCard/Close"
      WALLET_REFUND_PATH = "/API/EWallet/refund"
      # Each API is versioned on its own; these are the manual's current values.
      VERSIONS = {query: "1.3", cancel: "1.0", close: "1.1", wallet_refund: "1.0"}.freeze
      SUCCESS = "SUCCESS"
      WALLET_REFUNDED = "1000"
      # The bank will cancel the authorisation in its next batch.
      CANCEL_PENDING = "TRA20001"
      NOT_FOUND = %w[TRA10021 TRA20002].freeze
      AES_GCM = "1"
      EDGE_REFUSAL = 403
      # Rails adds these to `params`. NewebPay never sent them.
      ROUTING_KEYS = %w[controller action].freeze
      # One endpoint serves four actions, told apart by CloseType and Cancel.
      CLOSE_ACTIONS = {
        capture: {"CloseType" => 1}, refund: {"CloseType" => 2},
        cancel_capture: {"CloseType" => 1, "Cancel" => 1}, cancel_refund: {"CloseType" => 2, "Cancel" => 1}
      }.freeze

      attr_reader :credentials, :env

      # NewebPay has no shared test merchant, so there is no `.sandbox`
      # shortcut: register a test merchant and pass its keys with `env: :sandbox`.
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

      # Builds the form that sends the customer to NewebPay's payment page.
      #
      # @param options see {Checkout#initialize}
      # @return [HostedForm] render it in the customer's browser; NewebPay
      #   rejects server-side submissions and iframes (MPG02005)
      def checkout(**options)
        params = {"MerchantID" => credentials.merchant_id}.merge(Checkout.new(**options).to_vendor_params)
        trade_info = encrypt(params)
        HostedForm.new(action_url: url(Checkout::PATH), fields: {
          "MerchantID" => credentials.merchant_id, "TradeInfo" => trade_info, "TradeSha" => trade_sha(trade_info),
          "Version" => params.fetch("Version")
        })
      end

      # Verifies and decrypts a callback NewebPay POSTed to NotifyURL,
      # ReturnURL or CustomerURL.
      #
      # @param params [Hash, #to_unsafe_h] the POST body. In Rails prefer
      #   `request.request_parameters`, which excludes route parameters.
      # @raise [SignatureError] TradeSha was not made with this merchant's keys
      # @raise [DecryptionError] TradeInfo could not be read
      def notification(params)
        fields = (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h)
          .to_h { |name, value| [name.to_s, value.to_s] }
          .except(*ROUTING_KEYS)
        reject_aes_gcm!(fields)

        unless Signature.matches?(trade_sha(fields["TradeInfo"]), fields["TradeSha"])
          raise SignatureError.new("NewebPay notification failed TradeSha verification",
            zh: "藍新金流通知的 TradeSha 驗證失敗", ja: "NewebPay からの通知の TradeSha 検証に失敗しました")
        end

        PaymentNotification.new(read!(decrypt(fields["TradeInfo"])))
      end

      # Asks NewebPay for the current state of an order, to reconcile orders
      # whose notification never arrived.
      #
      # Do not poll with order numbers NewebPay may never have seen: after too
      # many misses within an hour it locks the merchant out of this API for
      # four hours (TRA10071).
      #
      # @param amount [Integer] the order's amount; NewebPay requires it and it is part of the request checksum
      # @return [Trade, nil] nil when NewebPay has no trade for this order
      #   number, which is normal if the customer never reached the payment page
      # @raise [SignatureError] the response's CheckCode does not verify
      def query(order_no:, amount:)
        params = {
          "MerchantID" => credentials.merchant_id, "Version" => VERSIONS.fetch(:query), "RespondType" => "JSON",
          "TimeStamp" => Time.now.to_i, "MerchantOrderNo" => order_no, "Amt" => Money.twd!(amount, :amount, "Amt")
        }.transform_values(&:to_s)
        params["CheckValue"] = Signature.check_value(params, **keys)

        fields = call(QUERY_PATH, params, params, "query")
        return nil if NOT_FOUND.include?(fields["Status"])

        succeed!(fields)
        verify_check_code!(fields)
        Trade.new(fields)
      end

      # Settles an authorised card payment (請款). Only needed when automatic
      # capture is switched off for the merchant.
      #
      # @param trade_no [String, nil] NewebPay's transaction number. When
      #   given, the order is looked up by it instead of by `order_no`, which
      #   NewebPay's own plugin switched to for reliability.
      # @return [CreditActionResult]
      def capture(order_no:, amount:, trade_no: nil)
        close(:capture, order_no, amount, trade_no)
      end

      # Refunds part or all of a captured card payment (退款). Instalment and
      # reward-point payments can only be refunded in full.
      # @return [CreditActionResult]
      def refund(order_no:, amount:, trade_no: nil)
        close(:refund, order_no, amount, trade_no)
      end

      # Withdraws a capture the bank has not processed yet (取消請款).
      # @return [CreditActionResult]
      def cancel_capture(order_no:, amount:, trade_no: nil)
        close(:cancel_capture, order_no, amount, trade_no)
      end

      # Withdraws a refund the bank has not processed yet (取消退款).
      # @return [CreditActionResult]
      def cancel_refund(order_no:, amount:, trade_no: nil)
        close(:cancel_refund, order_no, amount, trade_no)
      end

      # Releases an authorisation that will never be captured (取消授權).
      #
      # @param amount [Integer] must equal the authorised amount
      # @return [CreditActionResult] `pending?` when the bank will process it
      #   in its next batch
      def void_authorization(order_no:, amount:, trade_no: nil)
        params = card_params(:cancel, order_no, amount, trade_no)
        credit_action_result(succeed!(call_encrypted(CANCEL_PATH, params, "void_authorization"), SUCCESS, CANCEL_PENDING))
      end

      # Refunds a payment made with an e-wallet. It is final: NewebPay starts
      # the refund at once and it cannot be cancelled.
      #
      # @param payment_method [Symbol] one of PaymentMethods::REFUNDABLE_WALLETS
      # @return [WalletRefundResult]
      def refund_wallet(order_no:, amount:, payment_method:)
        wallet = Validation.one_of!(payment_method.to_s.downcase.to_sym, PaymentMethods::REFUNDABLE_WALLETS, :payment_method, "PaymentType")
        # Unlike every other call, this one encrypts JSON, not a query string,
        # and the manual's sample sends each value as a string.
        params = {
          "MerchantOrderNo" => order_no, "Amount" => Money.twd!(amount, :amount, "Amount"),
          "TimeStamp" => Time.now.to_i, "PaymentType" => PaymentMethods::SWITCHES.fetch(wallet)
        }.transform_values(&:to_s)
        encrypted = encrypt(JSON.generate(params))
        body = {
          "UID_" => credentials.merchant_id, "Version_" => VERSIONS.fetch(:wallet_refund), "EncryptData_" => encrypted,
          "RespondType_" => "JSON", "HashData_" => trade_sha(encrypted)
        }

        # The manual gives 1000 as this API's success. SUCCESS is accepted as
        # well: reading a refund that went through as a failure invites a
        # second one, which is the costlier mistake.
        fields = succeed!(call(WALLET_REFUND_PATH, body, params, "refund_wallet"), WALLET_REFUNDED, SUCCESS)
        details = wallet_refund_details(fields)
        WalletRefundResult.new(order_no: details.fetch("MerchantOrderNo", order_no), trade_no: details["TradeNo"],
          amount: details.fetch("RefundAmount", amount).to_i, refunded_at: TaipeiTime.parse(details["RefundDate"]),
          message: fields["Message"], raw: fields.merge(details).freeze)
      end

      # @return [String] hex ciphertext for arbitrary parameters, for debugging
      def encrypt(data)
        AesCipher.encrypt(data, **keys)
      end

      # @return [String] the plaintext of a TradeInfo or PostData_ value
      # @raise [DecryptionError]
      def decrypt(ciphertext)
        AesCipher.decrypt(ciphertext, **keys)
      end

      # @return [String] the TradeSha for an encrypted TradeInfo
      def trade_sha(trade_info)
        Signature.trade_sha(trade_info, **keys)
      end

      def inspect
        "#<#{self.class.name} merchant_id=#{credentials.merchant_id.inspect} env=#{env.inspect}>"
      end

      private

      def keys
        {hash_key: credentials.hash_key, hash_iv: credentials.hash_iv}
      end

      def url(path)
        "#{HOSTS.fetch(env)}#{path}"
      end

      # Wrong-sized keys otherwise surface as an OpenSSL error at the first
      # checkout, far from the configuration that caused it.
      def validate_key_sizes!
        {hash_key: AesCipher::KEY_BYTES, hash_iv: AesCipher::IV_BYTES}.each do |name, size|
          actual = credentials.public_send(name).bytesize
          next if actual == size

          raise ConfigurationError.new("#{name} must be #{size} characters for NewebPay (got #{actual})",
            zh: "藍新金流的 #{name} 必須為 #{size} 個字元（目前 #{actual}）",
            ja: "NewebPay の #{name} は #{size} 文字である必要があります（現在 #{actual} 文字）")
        end
      end

      # A merchant that sends EncryptType=1 at checkout gets callbacks
      # encrypted with AES-GCM, whose format the manual does not specify.
      def reject_aes_gcm!(fields)
        return unless fields["EncryptType"] == AES_GCM

        raise DecryptionError.new("NewebPay sent this notification with EncryptType=1 (AES-GCM), which is not supported; " \
          "leave EncryptType out of the checkout to receive AES-CBC",
          zh: "藍新金流以 EncryptType=1（AES-GCM）傳送此通知，目前尚未支援；請勿在結帳時帶入 EncryptType，以改用 AES-CBC",
          ja: "NewebPay がこの通知を EncryptType=1（AES-GCM）で送信しましたが、未対応です。" \
            "チェックアウト時に EncryptType を指定せず、AES-CBC で受信してください")
      end

      def read!(plaintext)
        fields = ResponseBody.parse(plaintext)
        return fields if fields.key?("Status")

        raise DecryptionError.new("decrypted NewebPay data has no Status field; it is not a NewebPay result",
          zh: "解密後的藍新金流資料缺少 Status 欄位，並非藍新金流的回傳結果",
          ja: "復号した NewebPay のデータに Status フィールドがありません。NewebPay の結果ではありません")
      end

      def card_params(api, order_no, amount, trade_no)
        params = {
          "RespondType" => "JSON", "Version" => VERSIONS.fetch(api), "Amt" => Money.twd!(amount, :amount, "Amt"),
          "MerchantOrderNo" => order_no, "TimeStamp" => Time.now.to_i, "IndexType" => trade_no ? 2 : 1
        }
        params["TradeNo"] = trade_no if trade_no
        params
      end

      def close(action, order_no, amount, trade_no)
        params = card_params(:close, order_no, amount, trade_no).merge(CLOSE_ACTIONS.fetch(action))
        credit_action_result(succeed!(call_encrypted(CLOSE_PATH, params, action.to_s)))
      end

      def call_encrypted(path, params, operation)
        params = params.transform_values(&:to_s)
        call(path, {"MerchantID_" => credentials.merchant_id, "PostData_" => encrypt(params)}, params, operation)
      end

      # @param body [Hash] what goes over the wire
      # @param params [Hash] the same request before encryption, for instrumentation
      # @return [Hash{String => String}] Status, Message and the fields of Result
      def call(path, body, params, operation)
        response = @http.post_form(url(path), body, log: {provider: PROVIDER, operation: operation, params: params})
        fields = ResponseBody.parse(response.body)
        return fields if fields.key?("Status")

        blocked_at_edge!(response) if response.status == EDGE_REFUSAL
        raise HttpError.new("unexpected response from NewebPay (HTTP #{response.status})", status: response.status,
          body: response.body, zh: "藍新金流回應格式不符預期（HTTP #{response.status}）",
          ja: "NewebPay から想定外のレスポンスが返されました（HTTP #{response.status}）")
      end

      # NewebPay's API never answers 403 itself. Its network edge does, and
      # integrators have traced that to the User-Agent of their HTTP library.
      def blocked_at_edge!(response)
        raise HttpError.new("NewebPay's network edge refused the request (HTTP 403) before it reached the API. " \
          "It is known to block some HTTP client names; try another with http: TaiwanPayments::HttpClient.new(user_agent: \"YourApp/1.0\")",
          status: response.status, body: response.body,
          zh: "藍新金流的網路邊界在請求到達 API 之前即拒絕（HTTP 403）。已知會封鎖部分 HTTP 用戶端名稱，" \
            "可用 http: TaiwanPayments::HttpClient.new(user_agent: \"YourApp/1.0\") 改用其他名稱",
          ja: "NewebPay のネットワークエッジが、API に届く前にリクエストを拒否しました（HTTP 403）。一部の HTTP クライアント名を" \
            "ブロックすることが知られています。http: TaiwanPayments::HttpClient.new(user_agent: \"YourApp/1.0\") で別の名前をお試しください")
      end

      def succeed!(fields, *accepted)
        accepted = [SUCCESS] if accepted.empty?
        return fields if accepted.include?(fields["Status"])

        code = fields["Status"]
        raise ApiError.new(code: code, provider: PROVIDER, vendor_message: fields["Message"],
          translation: ErrorCodes.translate(:newebpay_payment, code), translation_ja: ErrorCodes.translate(:newebpay_payment, code, :ja), raw: fields)
      end

      def verify_check_code!(fields)
        return if Signature.matches?(Signature.check_code(fields, **keys), fields["CheckCode"])

        raise SignatureError.new("NewebPay response failed CheckCode verification",
          zh: "藍新金流回應的 CheckCode 驗證失敗", ja: "NewebPay のレスポンスの CheckCode 検証に失敗しました")
      end

      def credit_action_result(fields)
        CreditActionResult.new(order_no: fields["MerchantOrderNo"], trade_no: fields["TradeNo"], amount: fields["Amt"].to_i,
          status_code: fields["Status"], message: fields["Message"], raw: fields.freeze)
      end

      # The refund's details arrive encrypted, signed the way a TradeInfo is.
      # By the time they are read the refund has happened and cannot be
      # undone, so details that fail to verify are left out instead of
      # raised: an exception here would look like a refund that failed and
      # invite a second one.
      def wallet_refund_details(fields)
        return {} unless Signature.matches?(trade_sha(fields["EncryptData"]), fields["HashData"])

        ResponseBody.parse(decrypt(fields["EncryptData"]))
      rescue DecryptionError
        {}
      end
    end
  end
end
