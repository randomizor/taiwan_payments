# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Client for ECPay's all-in-one payment product (全方位金流 AIO).
    #
    # @example
    #   client = TaiwanPayments::ECPay::PaymentClient.sandbox
    #   form = client.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
    #     items: ["Widget x2"], return_url: "https://shop.example/webhooks/ecpay")
    class PaymentClient
      PROVIDER = "ECPay"
      HOSTS = {sandbox: "https://payment-stage.ecpay.com.tw", production: "https://payment.ecpay.com.tw"}.freeze
      QUERY_PATH = "/Cashier/QueryTradeInfo/V5"
      ACTION_PATH = "/CreditDetail/DoAction"
      NOT_FOUND = "10200047"
      # Published by ECPay for anyone to test with: https://developers.ecpay.com.tw/?p=2856
      SANDBOX_CREDENTIALS = {merchant_id: "3002607", hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs"}.freeze
      # Rails adds these to `params`. They were never signed by ECPay, so they
      # are dropped for anyone who passes `params` instead of the POST body.
      ROUTING_KEYS = %w[controller action].freeze
      CREDIT_ACTIONS = {capture: "C", refund: "R", cancel_capture: "E", void_authorization: "N"}.freeze

      attr_reader :credentials, :env, :platform_id

      # @param env [Symbol] :sandbox or :production. Required, so that going
      #   live is always a deliberate choice.
      # @param platform_id [String, nil] only for platform merchants (特約合作平台商)
      def initialize(merchant_id:, hash_key:, hash_iv:, env:, platform_id: nil, http: HttpClient.new)
        @credentials = Credentials.new(merchant_id: merchant_id, hash_key: hash_key, hash_iv: hash_iv)
        @env = Environment.normalize(env)
        @platform_id = platform_id
        @http = http
        freeze
      end

      # A client for ECPay's shared public test merchant. Nothing to sign up for.
      def self.sandbox(**options)
        new(**SANDBOX_CREDENTIALS, env: :sandbox, **options)
      end

      # Builds the form that sends the customer to ECPay's payment page.
      #
      # @param options see {Checkout#initialize}
      # @return [HostedForm] render it in the customer's browser; ECPay rejects
      #   server-side submissions
      def checkout(**options)
        HostedForm.new(action_url: url(Checkout::PATH), fields: sign(Checkout.new(**options).to_vendor_params))
      end

      # Verifies and wraps a callback ECPay POSTed to ReturnURL,
      # OrderResultURL, PaymentInfoURL or ClientRedirectURL.
      #
      # @param params [Hash, #to_unsafe_h] the POST body. In Rails prefer
      #   `request.request_parameters`, which excludes route parameters.
      # @raise [SignatureError] the payload was not signed with this merchant's keys
      def notification(params)
        fields = (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h)
          .to_h { |name, value| [name.to_s, value.to_s] }
          .except(*ROUTING_KEYS)

        unless CheckMacValue.valid?(fields, hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)
          raise SignatureError.new("ECPay notification failed CheckMacValue verification",
            zh: "綠界通知的 CheckMacValue 驗證失敗", ja: "ECPay からの通知の CheckMacValue 検証に失敗しました")
        end

        PaymentNotification.new(fields)
      end

      # Asks ECPay for the current state of an order. Use it to reconcile
      # orders whose webhook never arrived; ECPay recommends waiting about ten
      # minutes after a card payment before the first query.
      #
      # @return [TradeInfo, nil] nil when ECPay has no trade for this order
      #   number, which is normal if the customer never reached the payment page
      # @raise [RateLimitedError] ECPay blocks callers that poll too fast
      def query(order_no:)
        response = post(QUERY_PATH, {"MerchantTradeNo" => order_no, "TimeStamp" => Time.now.to_i}, "query")
        fields = ResponseBody.parse(response.body)
        raise unexpected_response(response) unless fields.key?("TradeStatus")

        # Failure responses are acted on before the signature check: they never
        # produce a successful result, and when our keys are wrong the response
        # signature cannot verify, which would hide ECPay's actual explanation.
        if fields["TradeNo"].to_s.empty?
          return nil if fields["TradeStatus"] == NOT_FOUND

          raise api_error(fields["TradeStatus"], fields["RtnMsg"], fields)
        end

        verify_response!(response.body, fields)
        TradeInfo.new(fields)
      end

      # Settles an authorised card payment (關帳). Only needed when automatic
      # capture is switched off for the merchant.
      # @return [CreditActionResult]
      def capture(order_no:, trade_no:, amount:)
        credit_action(:capture, order_no, trade_no, amount)
      end

      # Refunds part or all of a captured card payment (退刷). Instalment and
      # reward-point payments can only be refunded in full.
      # @return [CreditActionResult]
      def refund(order_no:, trade_no:, amount:)
        credit_action(:refund, order_no, trade_no, amount)
      end

      # Undoes a capture that has not been settled yet (取消關帳).
      # @return [CreditActionResult]
      def cancel_capture(order_no:, trade_no:, amount:)
        credit_action(:cancel_capture, order_no, trade_no, amount)
      end

      # Releases an authorisation that will never be captured (放棄).
      # @return [CreditActionResult]
      def void_authorization(order_no:, trade_no:, amount:)
        credit_action(:void_authorization, order_no, trade_no, amount)
      end

      # @return [String] CheckMacValue for arbitrary parameters, for debugging
      def check_mac_value(params)
        CheckMacValue.generate(params, hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)
      end

      def inspect
        "#<#{self.class.name} merchant_id=#{credentials.merchant_id.inspect} env=#{env.inspect}>"
      end

      private

      def url(path)
        "#{HOSTS.fetch(env)}#{path}"
      end

      def sign(params)
        fields = {"MerchantID" => credentials.merchant_id}.merge(params)
        fields["PlatformID"] = platform_id.to_s if platform_id
        fields.merge(CheckMacValue::FIELD => check_mac_value(fields))
      end

      def post(path, params, operation)
        fields = sign(params.transform_values(&:to_s))
        response = @http.post_form(url(path), fields, log: {provider: PROVIDER, operation: operation, params: fields})
        if response.status == 403
          raise RateLimitedError.new("ECPay refused the request (HTTP 403): too many calls; wait about 30 minutes",
            status: 403, body: response.body, zh: "綠界拒絕請求（HTTP 403）：呼叫過於頻繁，請約 30 分鐘後再試",
            ja: "ECPay がリクエストを拒否しました（HTTP 403）。呼び出しが多すぎます。30 分ほど待ってから再試行してください")
        end
        response
      end

      def credit_action(action, order_no, trade_no, amount)
        params = {
          "MerchantTradeNo" => order_no,
          "TradeNo" => Validation.present!(trade_no, :trade_no, "TradeNo"),
          "Action" => CREDIT_ACTIONS.fetch(action),
          "TotalAmount" => Money.twd!(amount, :amount, "TotalAmount")
        }
        response = post(ACTION_PATH, params, action.to_s)
        fields = ResponseBody.parse(response.body)
        raise unexpected_response(response) unless fields.key?("RtnCode")
        raise api_error(fields["RtnCode"], fields["RtnMsg"], fields) unless fields["RtnCode"] == "1"

        CreditActionResult.new(order_no: fields["MerchantTradeNo"], trade_no: fields["TradeNo"], message: fields["RtnMsg"], raw: fields.freeze)
      end

      def verify_response!(body, fields)
        keys = {hash_key: credentials.hash_key, hash_iv: credentials.hash_iv}
        return if CheckMacValue.valid_body?(body, **keys) || CheckMacValue.valid?(fields, **keys)

        raise SignatureError.new("ECPay response failed CheckMacValue verification",
          zh: "綠界回應的 CheckMacValue 驗證失敗", ja: "ECPay のレスポンスの CheckMacValue 検証に失敗しました")
      end

      def api_error(code, vendor_message, raw)
        ApiError.new(code: code, provider: PROVIDER, vendor_message: vendor_message,
          translation: ErrorCodes.translate(:ecpay_payment, code), translation_ja: ErrorCodes.translate(:ecpay_payment, code, :ja), raw: raw)
      end

      def unexpected_response(response)
        HttpError.new("unexpected response from ECPay (HTTP #{response.status})", status: response.status,
          body: response.body, zh: "綠界回應格式不符預期（HTTP #{response.status}）",
          ja: "ECPay から想定外のレスポンスが返されました（HTTP #{response.status}）")
      end
    end
  end
end
