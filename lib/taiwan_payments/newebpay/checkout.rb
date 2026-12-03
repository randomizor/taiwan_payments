# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Builds the contents of `TradeInfo` for one MPG (Multi Payment Gateway)
    # order. Reference: manual NDNF-1.2.6, section 4.2.1.
    class Checkout
      PATH = "/MPG/mpg_gateway"
      # NewebPay refuses older versions with MPG02010, although the PHP
      # samples in its own manual still send 2.0.
      VERSION = "2.3"
      LANGUAGES = {"en" => "en", "ja" => "jp", "jp" => "jp", "zh_tw" => "zh-tw"}.freeze
      DESCRIPTION_CHARS = 50
      INSTALLMENT_TERMS = [3, 6, 8, 12, 18, 24, 30].freeze
      AES_CBC = "0"
      URL_OPTIONS = {
        notify_url: "NotifyURL", return_url: "ReturnURL", customer_url: "CustomerURL", client_back_url: "ClientBackURL"
      }.freeze

      # NewebPay's ReturnURL is not ECPay's. Here the server-to-server webhook
      # is `notify_url`, and `return_url` is where the customer's browser lands.
      #
      # @param order_no [String] your unique order number, 1-30 letters, digits or underscores (MerchantOrderNo)
      # @param amount [Integer] whole TWD (Amt)
      # @param description [String] shown on the payment page, up to 50 characters (ItemDesc)
      # @param notify_url [String, nil] server-to-server webhook for the payment result (NotifyURL)
      # @param return_url [String, nil] the browser is POSTed here with the result (ReturnURL)
      # @param customer_url [String, nil] the browser is POSTed here with an ATM/CVS/barcode payment code (CustomerURL)
      # @param client_back_url [String, nil] "back to shop" link on NewebPay's page (ClientBackURL)
      # @param payment_methods [Array<Symbol>] methods to offer, from PaymentMethods::SWITCHES. Empty
      #   leaves the choice to the merchant's back-office settings.
      # @param installments [Array<Integer>, Symbol, nil] offered instalment terms, e.g. [3, 6, 12], or :all (InstFlag)
      # @param redeem [Boolean] allow paying with card reward points (CreditRed)
      # @param email [String, nil] the payer's address, for NewebPay's own notices (Email)
      # @param email_editable [Boolean, nil] whether the payer may change it on the page (EmailModify)
      # @param language [Symbol, String, nil] :en or :ja; default is Traditional Chinese (LangType)
      # @param expires_on [Time, Date, String, nil] last day to pay by ATM, CVS code or barcode; NewebPay
      #   defaults to 7 days and allows 180 (ExpireDate)
      # @param trade_limit [Integer, nil] seconds the customer has to finish; NewebPay keeps it within 60-900 (TradeLimit)
      # @param comment [String, nil] a note from the shop shown on the page, up to 300 characters (OrderComment)
      # @param three_d_secure [Boolean] force 3D Secure for cards (P3D)
      # @param extra [Hash] raw vendor parameters for anything not modelled here, e.g. "CVSCOM" => 2.
      #   EncryptType 1 (AES-GCM) is refused.
      # @param timestamp [Time] NewebPay rejects a request more than 120 seconds from its clock (TimeStamp)
      def initialize(order_no:, amount:, description:, notify_url: nil, return_url: nil, customer_url: nil,
        client_back_url: nil, payment_methods: [], installments: nil, redeem: false, email: nil, email_editable: nil,
        language: nil, expires_on: nil, trade_limit: nil, comment: nil, three_d_secure: false, extra: {}, timestamp: Time.now)
        @order_no = Validation.format!(order_no, /\A[A-Za-z0-9_]{1,30}\z/, :order_no, "MerchantOrderNo",
          "must be 1-30 letters, digits or underscores", "必須為 1 至 30 碼英數字或底線", "1〜30 文字の英数字またはアンダースコアである必要があります")
        @amount = Money.twd!(amount, :amount, "Amt")
        @description = Validation.present!(description, :description, "ItemDesc")
        @urls = {notify_url:, return_url:, customer_url:, client_back_url:}.compact
        @urls.each { |name, url| Validation.http_url!(url, name, URL_OPTIONS.fetch(name)) }
        reject_shared_result_url!
        @switches = Array(payment_methods).map { |method| PaymentMethods.to_switch(method, :payment_methods) }
        @installments = vendor_installments(installments)
        @redeem = redeem
        @email = email && Validation.max_length!(email, 50, :email, "Email")
        @email_editable = email_editable
        @language = vendor_language(language)
        @expires_on = expires_on
        @trade_limit = trade_limit
        @comment = comment && Validation.max_length!(comment, 300, :comment, "OrderComment")
        @three_d_secure = three_d_secure
        @extra = reject_aes_gcm!(extra)
        @timestamp = timestamp
      end

      # @return [Hash{String => String}] the plaintext of TradeInfo, without MerchantID
      def to_vendor_params
        params = {
          # JSON is what NewebPay's own plugins ask for. It only decides the
          # shape of the callbacks; the request is a query string either way.
          "RespondType" => "JSON",
          "TimeStamp" => @timestamp.to_i,
          "Version" => VERSION,
          "MerchantOrderNo" => @order_no,
          "Amt" => @amount,
          "ItemDesc" => fit(@description)
        }
        # A nil extra is left out: NewebPay does not validate values such as
        # TokenTerm, so an accidental blank would be taken at its word.
        params.merge!(optional_params, @switches.to_h { |switch| [switch, 1] }, @extra.compact)
        params.to_h { |name, value| [name.to_s, value.to_s] }
      end

      private

      def optional_params
        @urls.transform_keys { |name| URL_OPTIONS.fetch(name) }.merge(
          "Email" => @email,
          "EmailModify" => boolean_flag(@email_editable),
          "LangType" => @language,
          "ExpireDate" => (TaipeiTime.date(@expires_on).delete("-") if @expires_on),
          "TradeLimit" => @trade_limit,
          "OrderComment" => @comment,
          "P3D" => (1 if @three_d_secure),
          "InstFlag" => @installments,
          "CreditRed" => (1 if @redeem)
        ).compact
      end

      def boolean_flag(value)
        return nil if value.nil?

        value ? 1 : 0
      end

      # NewebPay posts the same result to both addresses. If they were one
      # endpoint an order would be processed twice, and the manual warns
      # against it for that reason.
      def reject_shared_result_url!
        return if @urls[:notify_url].nil? || @urls[:notify_url] != @urls[:return_url]

        Validation.fail!(:return_url, "return_url (ReturnURL) must differ from notify_url (NotifyURL)",
          "return_url (ReturnURL) 不可與 notify_url (NotifyURL) 相同",
          "return_url (ReturnURL) には notify_url (NotifyURL) と異なる URL を指定してください")
      end

      # EncryptType=1 asks NewebPay for AES-GCM. The manual does not give its
      # format, so the gem can neither send such an order nor read the
      # callbacks it would lead to. Better to say so before the customer is
      # sent anywhere.
      def reject_aes_gcm!(extra)
        refused = extra.find { |name, value| name.to_s == "EncryptType" && !["", AES_CBC].include?(value.to_s) }
        return extra unless refused

        got = refused.last.inspect
        Validation.fail!(:extra,
          "extra (EncryptType) must be 0 or left out: AES-GCM (EncryptType=1) is not supported, and the gem encrypts with AES-CBC (got #{got})",
          "extra (EncryptType) 只能是 0 或不帶入：目前尚未支援 AES-GCM（EncryptType=1），gem 一律以 AES-CBC 加密（收到 #{got}）",
          "extra (EncryptType) は 0 にするか、指定しないでください。AES-GCM（EncryptType=1）には未対応で、gem は AES-CBC で暗号化します（受け取った値: #{got}）")
      end

      def vendor_installments(installments)
        return nil if installments.nil?
        # InstFlag=1 switches every term on and cannot be mixed with others.
        return "1" if installments.to_s == "all"

        terms = Array(installments).map { |term| Validation.one_of!(Money.whole_number(term) || term, INSTALLMENT_TERMS, :installments, "InstFlag") }
        terms.empty? ? nil : terms.join(",")
      end

      def vendor_language(language)
        return nil if language.nil?

        LANGUAGES[language.to_s.downcase.tr("-", "_")] || Validation.one_of!(language, %i[en ja zh_tw], :language, "LangType")
      end

      # The manual gives ItemDesc 50 characters and asks for no line breaks,
      # without saying what happens otherwise. The text is display-only, so a
      # long product name is shortened here instead of risking the checkout.
      def fit(text)
        text.to_s.gsub(/\s+/, " ").strip[0, DESCRIPTION_CHARS]
      end
    end
  end
end
