# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Builds the AioCheckOut/V5 parameters for one order.
    # Reference: https://developers.ecpay.com.tw/?p=2862
    class Checkout
      PATH = "/Cashier/AioCheckOut/V5"
      TRADE_DATE_FORMAT = "%Y/%m/%d %H:%M:%S"
      LANGUAGES = {"en" => "ENG", "ko" => "KOR", "ja" => "JPN", "zh_cn" => "CHI", "zh_tw" => "CHT"}.freeze
      ITEM_NAME_BYTES = 400
      DESCRIPTION_BYTES = 200
      URL_OPTIONS = {
        order_result_url: "OrderResultURL", client_back_url: "ClientBackURL", payment_info_url: "PaymentInfoURL",
        client_redirect_url: "ClientRedirectURL", item_url: "ItemURL"
      }.freeze

      # @param order_no [String] your unique order number, 1-20 letters/digits (MerchantTradeNo)
      # @param amount [Integer] whole TWD (TotalAmount)
      # @param description [String] shown on the payment page (TradeDesc)
      # @param items [Array<String>, String] item names shown on the payment page (ItemName)
      # @param return_url [String] server-to-server webhook for the payment result (ReturnURL)
      # @param payment_method [Symbol] :all or one of PaymentMethods::VENDOR_NAMES (ChoosePayment)
      # @param sub_method [String, nil] vendor code narrowing the method, e.g. "TAISHIN" (ChooseSubPayment)
      # @param ignore_methods [Array<Symbol>] methods hidden when payment_method is :all (IgnorePayment)
      # @param order_result_url [String, nil] browser is POSTed here with the result (OrderResultURL)
      # @param client_back_url [String, nil] "back to shop" link on ECPay's page (ClientBackURL)
      # @param payment_info_url [String, nil] webhook for ATM/CVS/barcode payment codes (PaymentInfoURL)
      # @param client_redirect_url [String, nil] browser is POSTed here with the payment code (ClientRedirectURL)
      # @param language [Symbol, String, nil] :en, :ja, :ko, :zh_cn; default is Traditional Chinese (Language)
      # @param extra_paid_info [Boolean] ask for card digits, bank codes etc. in the webhook (NeedExtraPaidInfo)
      # @param custom_fields [Array<String>] up to four 50-character values echoed back to you (CustomField1-4)
      # @param atm_expire_days [Integer, nil] 1-60 days to pay an ATM transfer (ExpireDate)
      # @param store_expire [Integer, nil] minutes for :cvs, days for :barcode (StoreExpireDate)
      # @param store_descriptions [Array<String>] up to four lines printed at the kiosk (Desc_1-4)
      # @param installments [Array<Integer>, nil] offered instalment terms, e.g. [3, 6, 12] (CreditInstallment)
      # @param redeem [Boolean] allow paying with card reward points (Redeem)
      # @param union_pay [Integer, nil] 0 customer chooses, 1 UnionPay only, 2 hide UnionPay (UnionPay)
      # @param extra [Hash] raw vendor parameters for anything not modelled here, e.g. periodic billing
      # @param trade_date [Time] order creation time (MerchantTradeDate)
      def initialize(order_no:, amount:, description:, items:, return_url:, payment_method: :all, sub_method: nil,
        ignore_methods: [], order_result_url: nil, client_back_url: nil, payment_info_url: nil,
        client_redirect_url: nil, item_url: nil, remark: nil, store_id: nil, language: nil,
        extra_paid_info: false, custom_fields: [], atm_expire_days: nil, store_expire: nil,
        store_descriptions: [], installments: nil, redeem: false, union_pay: nil, extra: {}, trade_date: Time.now)
        @order_no = Validation.format!(order_no, /\A[A-Za-z0-9]{1,20}\z/, :order_no, "MerchantTradeNo",
          "must be 1-20 letters or digits", "必須為 1 至 20 碼英數字", "1〜20 文字の英数字である必要があります")
        @amount = Money.twd!(amount, :amount, "TotalAmount")
        @description = Validation.present!(description, :description, "TradeDesc")
        @items = Array(items).map(&:to_s)
        Validation.present!(@items.join, :items, "ItemName")
        @return_url = Validation.http_url!(return_url, :return_url, "ReturnURL")
        @payment_method = PaymentMethods.to_vendor(payment_method, :payment_method)
        @sub_method = sub_method
        @ignore_methods = Array(ignore_methods).map { |method| PaymentMethods.to_vendor(method, :ignore_methods) }
        @urls = {order_result_url:, client_back_url:, payment_info_url:, client_redirect_url:, item_url:}.compact
        @urls.each { |name, url| Validation.http_url!(url, name, URL_OPTIONS.fetch(name)) }
        reject_shared_result_url!
        @remark = remark
        @store_id = store_id
        @language = vendor_language(language)
        @extra_paid_info = extra_paid_info
        @custom_fields = limited_list(custom_fields, :custom_fields, "CustomField", 50)
        @atm_expire_days = atm_expire_days
        @store_expire = store_expire
        @store_descriptions = limited_list(store_descriptions, :store_descriptions, "Desc_", 20)
        @installments = Array(installments)
        @redeem = redeem
        @union_pay = union_pay
        @extra = extra
        @trade_date = trade_date
      end

      # @return [Hash{String => String}] unsigned vendor parameters, without MerchantID
      def to_vendor_params
        params = {
          "MerchantTradeNo" => @order_no,
          "MerchantTradeDate" => TaipeiTime.format(@trade_date, TRADE_DATE_FORMAT),
          "PaymentType" => "aio",
          "TotalAmount" => @amount,
          "TradeDesc" => fit(@description, DESCRIPTION_BYTES),
          "ItemName" => fit(@items.join("#"), ITEM_NAME_BYTES),
          "ReturnURL" => @return_url,
          "ChoosePayment" => @payment_method,
          "EncryptType" => 1
        }
        params.merge!(optional_params, numbered("CustomField", @custom_fields), numbered("Desc_", @store_descriptions), @extra)
        params.to_h { |name, value| [name.to_s, value.to_s] }
      end

      private

      def optional_params
        {
          "ChooseSubPayment" => @sub_method,
          "IgnorePayment" => (@ignore_methods.join("#") unless @ignore_methods.empty?),
          "Remark" => @remark,
          "StoreID" => @store_id,
          "Language" => @language,
          "NeedExtraPaidInfo" => ("Y" if @extra_paid_info),
          "ExpireDate" => @atm_expire_days,
          "StoreExpireDate" => @store_expire,
          "CreditInstallment" => (@installments.join(",") unless @installments.empty?),
          "Redeem" => ("Y" if @redeem),
          "UnionPay" => @union_pay
        }.merge(@urls.transform_keys { |name| URL_OPTIONS.fetch(name) }).compact
      end

      def numbered(prefix, values)
        values.each_with_index.to_h { |value, index| ["#{prefix}#{index + 1}", value] }.reject { |_, value| value.to_s.empty? }
      end

      def limited_list(values, field, vendor_prefix, max_length)
        list = Array(values)
        if list.size > 4
          Validation.fail!(field, "#{field} accepts at most 4 values (#{vendor_prefix}1-4)", "#{field} 最多 4 個值（#{vendor_prefix}1-4）",
            "#{field} に指定できる値は 4 つまでです（#{vendor_prefix}1-4）")
        end
        list.each_with_index { |value, index| Validation.max_length!(value, max_length, field, "#{vendor_prefix}#{index + 1}") }
      end

      # ECPay sends the same result fields to both URLs. If they were one
      # endpoint, an order would be processed twice and the browser would be
      # shown the plain-text webhook acknowledgement.
      def reject_shared_result_url!
        return unless @urls[:order_result_url] == @return_url

        Validation.fail!(:order_result_url, "order_result_url (OrderResultURL) must differ from return_url (ReturnURL)",
          "order_result_url (OrderResultURL) 不可與 return_url (ReturnURL) 相同",
          "order_result_url (OrderResultURL) には return_url (ReturnURL) と異なる URL を指定してください")
      end

      def vendor_language(language)
        return nil if language.nil?

        text = language.to_s
        code = LANGUAGES[text.downcase.tr("-", "_")] || LANGUAGES.values.find { |vendor| vendor.casecmp?(text) }
        code || Validation.one_of!(language, LANGUAGES.keys.map(&:to_sym), :language, "Language")
      end

      # ECPay truncates over-long text after the signature has been computed,
      # which corrupts the last character and makes the checksum fail, losing
      # the order. Both fields are display-only, so they are shortened here,
      # on a character boundary, before signing. The limit is applied in bytes
      # because the vendor docs do not say which unit they count and bytes is
      # the safe reading for Chinese text.
      def fit(text, max_bytes)
        return text if text.bytesize <= max_bytes

        text.byteslice(0, max_bytes).scrub("")
      end
    end
  end
end
