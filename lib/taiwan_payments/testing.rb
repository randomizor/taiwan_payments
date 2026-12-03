# frozen_string_literal: true

require_relative "../taiwan_payments"

module TaiwanPayments
  # Builds vendor payloads that are signed or encrypted exactly as the vendor
  # would, so an application can test its webhook endpoints and API handling
  # without a sandbox account or network access.
  #
  #   require "taiwan_payments/testing"
  #   params = TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1", amount: 500)
  #   post "/webhooks/ecpay", params: params
  module Testing
    ECPAY_TIME = "%Y/%m/%d %H:%M:%S"

    module_function

    # A payment result as POSTed to ReturnURL / OrderResultURL.
    #
    # @param paid [Boolean] false builds a failed payment
    # @param simulated [Boolean] true marks it as a back-office "simulate payment"
    # @param vendor_fields [Hash] extra or overriding raw ECPay fields
    # @return [Hash{String => String}]
    def ecpay_payment_notification(client, order_no:, amount:, paid: true, simulated: false,
      payment_type: "Credit_CreditCard", trade_no: nil, paid_at: Time.now, **vendor_fields)
      fields = ecpay_common_fields(client, order_no, amount, trade_no, paid_at).merge(
        "RtnCode" => paid ? "1" : "10100058",
        "RtnMsg" => paid ? "交易成功" : "Pay fail.",
        "PaymentDate" => paid ? TaipeiTime.format(paid_at, ECPAY_TIME) : "",
        "PaymentType" => payment_type,
        "PaymentTypeChargeFee" => "0",
        "SimulatePaid" => simulated ? "1" : "0"
      )
      ecpay_sign(client, fields, vendor_fields)
    end

    # A "payment code issued" callback as POSTed to PaymentInfoURL for ATM,
    # convenience store code and barcode payments.
    #
    # @param payment_method [Symbol] :atm, :cvs or :barcode
    # @return [Hash{String => String}]
    def ecpay_payment_code_notification(client, order_no:, amount:, payment_method: :atm,
      trade_no: nil, expires_at: Time.now + (3 * 86_400), **vendor_fields)
      specifics =
        case payment_method
        when :atm
          {"RtnCode" => "2", "RtnMsg" => "Get VirtualAccount Succeeded", "PaymentType" => "ATM_LAND",
           "BankCode" => "005", "vAccount" => "5219111811417485", "ExpireDate" => TaipeiTime.format(expires_at, "%Y/%m/%d")}
        when :cvs
          {"RtnCode" => "10100073", "RtnMsg" => "Get CVS Code Succeeded.", "PaymentType" => "CVS_CVS", "PaymentNo" => "LLL22251222",
           "Barcode1" => "", "Barcode2" => "", "Barcode3" => "", "ExpireDate" => TaipeiTime.format(expires_at, ECPAY_TIME)}
        when :barcode
          {"RtnCode" => "10100073", "RtnMsg" => "Get CVS Code Succeeded.", "PaymentType" => "BARCODE_BARCODE", "PaymentNo" => "",
           "Barcode1" => "1511236EA", "Barcode2" => "3453011539919158", "Barcode3" => "151123000000100",
           "ExpireDate" => TaipeiTime.format(expires_at, ECPAY_TIME)}
        else
          raise ArgumentError, "payment_method must be :atm, :cvs or :barcode"
        end
      ecpay_sign(client, ecpay_common_fields(client, order_no, amount, trade_no, Time.now).merge(specifics), vendor_fields)
    end

    # The body QueryTradeInfo answers with, for stubbing the HTTP call.
    #
    # @param status [Symbol] :paid, :unpaid or :failed
    # @return [String]
    def ecpay_trade_query_body(client, order_no:, amount:, status: :paid, payment_type: "Credit_CreditCard",
      trade_no: nil, paid_at: Time.now, **vendor_fields)
      paid = status == :paid
      fields = ecpay_common_fields(client, order_no, amount, trade_no, paid_at).except("RtnCode", "RtnMsg").merge(
        "HandlingCharge" => "0",
        "ItemName" => "Test item",
        "PaymentDate" => paid ? TaipeiTime.format(paid_at, ECPAY_TIME) : "",
        "PaymentType" => paid ? payment_type : "",
        "PaymentTypeChargeFee" => "0",
        "TradeStatus" => {paid: "1", unpaid: "0", failed: "10200095"}.fetch(status)
      ).merge(vendor_fields.transform_keys(&:to_s)).transform_values(&:to_s)

      # ECPay sends these bodies unescaped and in signing order.
      ordered = fields.sort_by { |name, _| name.downcase }
      "#{ordered.map { |name, value| "#{name}=#{value}" }.join("&")}&CheckMacValue=#{client.check_mac_value(fields)}"
    end

    # A response body from ECPay's e-invoice API, encrypted with the client's
    # keys, for stubbing the HTTP call.
    #
    #   stub_request(:post, %r{/B2CInvoice/Issue})
    #     .to_return(body: TaiwanPayments::Testing.ecpay_invoice_issued_body(client))
    #
    # @param client [ECPay::InvoiceClient]
    # @param data [Hash] the decrypted payload, e.g. {"RtnCode" => 1, "InvoiceNo" => "AB12345678"}
    # @return [String]
    def ecpay_invoice_body(client, data)
      credentials = client.credentials
      JSON.generate(
        "PlatformID" => 0,
        "MerchantID" => credentials.merchant_id,
        "RpHeader" => {"Timestamp" => Time.now.to_i},
        "TransCode" => 1,
        "TransMsg" => "Success",
        "Data" => ECPay::AesCipher.encrypt(data.transform_keys(&:to_s), hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)
      )
    end

    # The body of a successful Issue call.
    #
    # @return [String]
    def ecpay_invoice_issued_body(client, invoice_no: "AB12345678", issued_at: Time.now, random_number: "1234")
      ecpay_invoice_body(client, "RtnCode" => 1, "RtnMsg" => "開立發票成功", "InvoiceNo" => invoice_no,
        "InvoiceDate" => TaipeiTime.format(issued_at, "%Y-%m-%d %H:%M:%S"), "RandomNumber" => random_number)
    end

    # A refusal from any e-invoice call, e.g. code 5070357 when the order
    # number already has an invoice.
    #
    # @return [String]
    def ecpay_invoice_error_body(client, code:, message: "")
      ecpay_invoice_body(client, "RtnCode" => code, "RtnMsg" => message)
    end

    # Decrypts a request body the InvoiceClient sent, to assert on what would
    # have reached ECPay.
    #
    #   expect(a_request(:post, %r{/B2CInvoice/Issue}).with { |request|
    #     TaiwanPayments::Testing.ecpay_invoice_request(client, request.body)["SalesAmount"] == 1000
    #   }).to have_been_made
    #
    # @return [Hash] the vendor fields
    def ecpay_invoice_request(client, body)
      credentials = client.credentials
      ECPay::AesCipher.decrypt(JSON.parse(body).fetch("Data"), hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)
    end

    def ecpay_common_fields(client, order_no, amount, trade_no, time)
      {
        "MerchantID" => client.credentials.merchant_id,
        "MerchantTradeNo" => order_no,
        "StoreID" => "",
        "TradeNo" => trade_no || TaipeiTime.format(time, "%y%m%d%H%M%S") + "0001",
        "TradeAmt" => amount,
        "TradeDate" => TaipeiTime.format(time - 60, ECPAY_TIME),
        "CustomField1" => "", "CustomField2" => "", "CustomField3" => "", "CustomField4" => ""
      }
    end
    private_class_method :ecpay_common_fields

    def ecpay_sign(client, fields, overrides)
      fields = fields.merge(overrides.transform_keys(&:to_s)).transform_values(&:to_s)
      fields.merge("CheckMacValue" => client.check_mac_value(fields))
    end
    private_class_method :ecpay_sign
  end
end
