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
    NEWEBPAY_TIME = "%Y-%m-%d %H:%M:%S"
    NEWEBPAY_NO_TIME = "0000-00-00 00:00:00"
    EZPAY_TIME = "%Y-%m-%d %H:%M:%S"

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

    # A payment result as NewebPay POSTs it to NotifyURL and ReturnURL: an
    # envelope around a TradeInfo encrypted with the client's keys.
    #
    #   params = TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: "ORD1", amount: 500)
    #   post "/webhooks/newebpay", params: params
    #
    # @param client [NewebPay::PaymentClient]
    # @param paid [Boolean] false builds a failed payment
    # @param respond_type [String] "JSON", which the gem's checkout asks for, or "String"
    # @param vendor_fields [Hash] extra or overriding raw fields inside TradeInfo
    # @return [Hash{String => String}] Status, MerchantID, Version, TradeInfo and TradeSha
    def newebpay_payment_notification(client, order_no:, amount:, paid: true, payment_type: "CREDIT", trade_no: nil,
      paid_at: Time.now, respond_type: "JSON", **vendor_fields)
      result = newebpay_common_fields(client, order_no, amount, trade_no, paid_at, payment_type).merge(
        "RespondType" => respond_type, "PayTime" => paid ? TaipeiTime.format(paid_at, NEWEBPAY_TIME) : "",
        "IP" => "203.0.113.7", "EscrowBank" => "HNCB"
      )
      # Exp is in every recorded card callback, though not in the manual's table.
      result.merge!(NEWEBPAY_CARD_FIELDS, "Exp" => "2912", "TokenUseStatus" => "0") if payment_type == "CREDIT"
      status, message = paid ? %w[SUCCESS 授權成功] : %w[MPG03009 交易失敗]
      newebpay_envelope(client, status, message, result, vendor_fields, respond_type)
    end

    # A "payment code issued" callback as NewebPay POSTs it to CustomerURL
    # for ATM, convenience store code and barcode payments.
    #
    # @param payment_method [Symbol] :atm, :cvs or :barcode
    # @return [Hash{String => String}] Status, MerchantID, Version, TradeInfo and TradeSha
    def newebpay_payment_code_notification(client, order_no:, amount:, payment_method: :atm, trade_no: nil,
      expires_at: Time.now + (7 * 86_400), respond_type: "JSON", **vendor_fields)
      specifics =
        case payment_method
        when :atm then {"PaymentType" => "VACC", "BankCode" => "008", "CodeNo" => "9103522175887271"}
        when :cvs then {"PaymentType" => "CVS", "CodeNo" => "CAT16412345678"}
        when :barcode
          {"PaymentType" => "BARCODE", "Barcode_1" => "1511236EA", "Barcode_2" => "3453011539919158", "Barcode_3" => "151123000000100"}
        else
          raise ArgumentError, "payment_method must be :atm, :cvs or :barcode"
        end
      result = newebpay_common_fields(client, order_no, amount, trade_no, Time.now, specifics.fetch("PaymentType")).merge(
        # The manual gives ExpireTime as "235959"; recorded callbacks have colons.
        "ExpireDate" => TaipeiTime.format(expires_at, "%Y-%m-%d"), "ExpireTime" => TaipeiTime.format(expires_at, "%H:%M:%S")
      ).merge(specifics)
      newebpay_envelope(client, "SUCCESS", "取號成功", result, vendor_fields, respond_type)
    end

    # The body QueryTradeInfo answers with, for stubbing the HTTP call.
    #
    # @param status [Symbol] :paid, :unpaid, :failed, :cancelled or :refunded
    # @return [String]
    def newebpay_trade_query_body(client, order_no:, amount:, status: :paid, payment_type: "CREDIT", trade_no: nil,
      paid_at: Time.now, **vendor_fields)
      paid = status == :paid
      result = newebpay_common_fields(client, order_no, amount, trade_no, paid_at, payment_type).merge(
        "TradeStatus" => NewebPay::Trade::STATUSES.key(status) || raise(ArgumentError, "unknown status #{status.inspect}"),
        "CreateTime" => TaipeiTime.format(paid_at - 60, NEWEBPAY_TIME),
        # An order nobody paid comes back with a zero date, not an empty value.
        "PayTime" => paid ? TaipeiTime.format(paid_at, NEWEBPAY_TIME) : NEWEBPAY_NO_TIME,
        "FundTime" => "0000-00-00"
      )
      if payment_type == "CREDIT"
        result.merge!(NEWEBPAY_CARD_FIELDS, "CloseAmt" => nil, "CloseStatus" => "0",
          "BackBalance" => amount.to_s, "BackStatus" => "0", "RespondMsg" => "授權成功")
      end
      result.merge!(vendor_fields.transform_keys(&:to_s))
      result["CheckCode"] = NewebPay::Signature.check_code(result, **newebpay_keys(client))
      JSON.generate("Status" => "SUCCESS", "Message" => "查詢成功", "Result" => result)
    end

    # The body a credit card capture, refund or cancellation answers with.
    #
    # @param status [String] "SUCCESS", or "TRA20001" for a cancellation the bank will batch
    # @return [String]
    def newebpay_credit_action_body(client, order_no:, amount:, trade_no: nil, status: "SUCCESS", message: "請款資料新增成功")
      result = newebpay_common_fields(client, order_no, amount, trade_no, Time.now, nil).except("PaymentType")
      JSON.generate("Status" => status, "Message" => message, "Result" => result)
    end

    # The body a successful e-wallet refund answers with: its details are
    # encrypted with the client's keys, as NewebPay's are.
    #
    # @return [String]
    def newebpay_wallet_refund_body(client, order_no:, amount:, trade_no: nil, refunded_at: Time.now)
      details = {
        "TradeNo" => trade_no || newebpay_trade_no(refunded_at), "BankMessage" => "", "BankCode" => "", "MerchantOrderNo" => order_no,
        "RefundAmount" => amount.to_s, "RefundDate" => TaipeiTime.format(refunded_at, NEWEBPAY_TIME)
      }
      encrypted = client.encrypt(JSON.generate(details))
      JSON.generate("Status" => "1000", "Message" => "退款申請完成", "EncryptData" => encrypted, "HashData" => client.trade_sha(encrypted),
        "UID" => client.credentials.merchant_id, "Version" => "1.0", "Encoding" => "")
    end

    # A refusal from any NewebPay API, e.g. code "TRA10035" when a payment
    # cannot be refunded yet.
    #
    # @return [String]
    def newebpay_error_body(code:, message: "")
      JSON.generate("Status" => code, "Message" => message, "Result" => [])
    end

    # Decrypts a request body the PaymentClient sent to a capture, refund or
    # cancel API, to assert on what would have reached NewebPay.
    #
    #   expect(a_request(:post, %r{/API/CreditCard/Close}).with { |request|
    #     TaiwanPayments::Testing.newebpay_request(client, request.body)["Amt"] == "500"
    #   }).to have_been_made
    #
    # @return [Hash{String => String}] the vendor fields
    def newebpay_request(client, body)
      form = PhpCompat.parse_query(body)
      plaintext = client.decrypt(form["PostData_"] || form.fetch("EncryptData_"))
      # The e-wallet API encrypts JSON; the others a query string.
      plaintext.start_with?("{") ? JSON.parse(plaintext) : PhpCompat.parse_query(plaintext)
    end

    # A successful response body from ezPay's e-invoice API, for stubbing the
    # HTTP call. The details are signed with the client's keys the way ezPay
    # signs an invoice, so they pass the client's CheckCode verification.
    #
    #   stub_request(:post, %r{/Api/invoice_search})
    #     .to_return(body: TaiwanPayments::Testing.ezpay_invoice_body(client, "InvoiceNumber" => "AB12345678", ...))
    #
    # @param client [EzPay::InvoiceClient]
    # @param result [Hash] the fields of Result
    # @return [String]
    def ezpay_invoice_body(client, result)
      ezpay_envelope(client, result, "")
    end

    # The body of a successful issue or trigger call.
    #
    # @return [String]
    def ezpay_invoice_issued_body(client, order_no:, amount:, invoice_no: "AB12345678", random_number: "1234", issued_at: Time.now)
      ezpay_envelope(client, {
        "InvoiceTransNo" => TaipeiTime.format(issued_at, "%y%m%d%H%M%S") + "00001", "MerchantOrderNo" => order_no, "TotalAmt" => amount,
        "InvoiceNumber" => invoice_no, "RandomNum" => random_number, "CreateTime" => TaipeiTime.format(issued_at, EZPAY_TIME)
      }, "電子發票開立成功")
    end

    # A refusal from any ezPay e-invoice call, e.g. code "LIB10003" when the
    # order number already has an invoice.
    #
    # @return [String]
    def ezpay_invoice_error_body(code:, message: "")
      JSON.generate("Status" => code, "Message" => message, "Result" => "")
    end

    # The body ezPay answers a mobile barcode or donation code check with:
    # the verdict is encrypted and signed with the client's keys.
    #
    # @param value [String] the barcode or code that was asked about
    # @param exists [Boolean] what the Ministry of Finance is to have said
    # @return [String]
    def ezpay_check_body(client, value, exists: true)
      barcode = value.to_s.start_with?("/")
      # The answer spells the donation code's field with a small c.
      result = EzPay::AesCipher.encrypt({(barcode ? "CellphoneBarcode" : "Lovecode") => value.to_s, "IsExist" => exists ? "Y" : "N"},
        **ezpay_keys(client))
      JSON.generate("Status" => "SUCCESS", "Message" => "查詢成功", "APIID" => barcode ? "barCodeCheck" : "LoveCodeCheck", "Version" => "1.0",
        "MerchantID" => client.credentials.merchant_id, "Result" => result,
        "CheckCode" => EzPay::Signature.result_check_code(result, **ezpay_keys(client)))
    end

    # Decrypts a request body the EzPay::InvoiceClient sent, to assert on
    # what would have reached ezPay.
    #
    #   expect(a_request(:post, %r{/Api/invoice_issue}).with { |request|
    #     TaiwanPayments::Testing.ezpay_invoice_request(client, request.body)["TotalAmt"] == "1000"
    #   }).to have_been_made
    #
    # @return [Hash{String => String}] the vendor fields
    def ezpay_invoice_request(client, body)
      PhpCompat.parse_query(EzPay::AesCipher.decrypt(PhpCompat.parse_query(body).fetch("PostData_"), **ezpay_keys(client)))
    end

    NEWEBPAY_CARD_FIELDS = {
      "RespondCode" => "00", "Auth" => "115468", "Card6No" => "400022", "Card4No" => "1111", "AuthBank" => "KGI",
      "Inst" => 0, "InstFirst" => 0, "InstEach" => 0, "ECI" => "", "PaymentMethod" => "CREDIT"
    }.freeze
    private_constant :NEWEBPAY_CARD_FIELDS

    def newebpay_common_fields(client, order_no, amount, trade_no, time, payment_type)
      {
        "MerchantID" => client.credentials.merchant_id,
        "Amt" => amount,
        "TradeNo" => trade_no || newebpay_trade_no(time),
        "MerchantOrderNo" => order_no,
        "PaymentType" => payment_type
      }
    end
    private_class_method :newebpay_common_fields

    def newebpay_trade_no(time)
      TaipeiTime.format(time, "%y%m%d%H%M%S") + "00001"
    end
    private_class_method :newebpay_trade_no

    def newebpay_keys(client)
      {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}
    end
    private_class_method :newebpay_keys

    def ezpay_envelope(client, result, message)
      result = {"MerchantID" => client.credentials.merchant_id}.merge(result.transform_keys(&:to_s))
      result["CheckCode"] ||= EzPay::Signature.check_code(result, **ezpay_keys(client))
      # ezPay sends Result as a JSON document inside a string.
      JSON.generate("Status" => "SUCCESS", "Message" => message, "Result" => JSON.generate(result))
    end
    private_class_method :ezpay_envelope

    def ezpay_keys(client)
      {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}
    end
    private_class_method :ezpay_keys

    # NewebPay answers in the format the checkout asked for: with "JSON" the
    # details sit under Result with numbers as numbers, with "String"
    # everything is one flat query string.
    def newebpay_envelope(client, status, message, result, overrides, respond_type)
      result = result.merge(overrides.transform_keys(&:to_s))
      head = {"Status" => status, "Message" => message}
      plaintext = (respond_type == "String") ? PhpCompat.http_build_query(head.merge(result)) : JSON.generate(head.merge("Result" => result))
      trade_info = client.encrypt(plaintext)
      {
        "Status" => status, "MerchantID" => client.credentials.merchant_id, "Version" => NewebPay::Checkout::VERSION,
        "TradeInfo" => trade_info, "TradeSha" => client.trade_sha(trade_info)
      }
    end
    private_class_method :newebpay_envelope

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
