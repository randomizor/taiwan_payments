# frozen_string_literal: true

module EzPayHelpers
  HOST = "https://cinv.ezpay.com.tw"
  # The sample merchant and keys that ezPay's e-invoice manual (EZP_INVI_1.2.2)
  # prints in appendices 1 and 2.
  MANUAL_CREDENTIALS = {merchant_id: "3622183", hash_key: "abcdefghijklmnopqrstuvwxyzabcdef", hash_iv: "1234567891234567"}.freeze
  # The ones in the manual for the barcode and donation code checks
  # (EZP_BDV_1.0.1), which prints requests and responses made with them.
  CHECK_CREDENTIALS = {merchant_id: "3883991", hash_key: "rsBjnIvMG3VMMWsEynTK3PWiGccHuYiV", hash_iv: "SdsatSdXm1vH7N3T"}.freeze

  def ezpay_client(**options)
    TaiwanPayments::EzPay::InvoiceClient.new(**MANUAL_CREDENTIALS, env: :sandbox, **options)
  end

  def ezpay_check_client(**options)
    TaiwanPayments::EzPay::InvoiceClient.new(**CHECK_CREDENTIALS, env: :sandbox, **options)
  end

  def ezpay_keys
    MANUAL_CREDENTIALS.slice(:hash_key, :hash_iv)
  end

  def ezpay_check_keys
    CHECK_CREDENTIALS.slice(:hash_key, :hash_iv)
  end

  # A sample response printed in the manual; see spec/fixtures/README.md.
  def ezpay_manual(name)
    fixture("ezpay/manual/#{name}").strip
  end

  # Appendix 1 of the manual: the fields of an invoice, in the order its
  # PHP sample lists them, and the PostData_ they encrypt to.
  def manual_issue_vector
    {
      params: {
        "RespondType" => "JSON", "Version" => "1.4", "TimeStamp" => "1444963784", "TransNum" => "",
        "MerchantOrderNo" => "201409170000001", "BuyerName" => "王大品", "BuyerUBN" => "54352706",
        "BuyerAddress" => "台北市南港區南港路二段97號8樓", "BuyerEmail" => "54352706@pay2go.com", "Category" => "B2B",
        "TaxType" => "1", "TaxRate" => "5", "Amt" => "490", "TaxAmt" => "10", "TotalAmt" => "500", "CarrierType" => "",
        "CarrierNum" => "", "LoveCode" => "", "PrintFlag" => "Y", "ItemName" => "商品一|商品二", "ItemCount" => "1|2",
        "ItemUnit" => "個|個", "ItemPrice" => "300|100", "ItemAmt" => "300|200", "Comment" => "備註",
        "CreateStatusTime" => "", "Status" => "1"
      },
      post_data: ezpay_manual("issue_post_data.txt")
    }
  end

  # Appendix 2: the five fields of an issued invoice and their CheckCode.
  def manual_check_code_vector
    {
      fields: {"MerchantID" => "3622183", "MerchantOrderNo" => "201409170000001", "InvoiceTransNo" => "14061313541640927",
               "TotalAmt" => "500", "RandomNum" => "0142"},
      check_code: "303AB800650B724733B5D91CBCE075D9EA09E4CDE9CD33461D45F07D5EC7EECB"
    }
  end

  # EZP_BDV_1.0.1, appendices 1 to 4: a mobile barcode check from request to
  # decrypted answer, and the donation code answer beside it.
  def manual_barcode_check_vector
    {
      plaintext: "TimeStamp=1589261733&CellphoneBarcode=%2FAAA.CCC",
      post_data: "ed2d2219af6cc92b9504be630658c70bd5eea80358a675cfa2e2f110002b92af" \
        "244814d24a937c339e7ce938b4a32653daf85ba9a871b8003b0a5aed4db5e9bf",
      check_value: "5D7A25D069D176C187A5161B77064DB1E49C4A7BEBC56D2A1CEBF743D019820B",
      result: "0628256c389824ce257c6e8796707aa3bc803d2245f4894261dbae64ff9a51f3" \
        "4f519b79c3fd8892157a8703779ab7639c62c3d078e7c8a09006a27f4f8aefbb",
      result_plaintext: "CellphoneBarcode=%2FAAA.CCC&IsExist=N",
      check_code: "052E06C3720642DE306C1C33F921713EA4BA6DB9970C78F6C98952D4E69E85F7"
    }
  end

  def manual_donation_code_check_vector
    {
      # The form example of section 5: a request whose padding only a
      # 32-byte block explains (29 bytes of it).
      plaintext: "TimeStamp=1589511440&LoveCode=01234",
      post_data: "5e6541f62e8fcc195e876d55417cdc176dc621559fff78b096cae352ccb546e4" \
        "2e102c63db5e586eb87713aaa13323385eb1e9006fc8cbbb6d00458ffd46c422",
      check_value: "DA5016ED7D5A6641A7FF3CB01CDF5E9DCD8C913261D81D7BC8EC9BBDDE9C57A7",
      result: "f2d66e82840fc9c831f4fae144c083f0ea59a99a4f726ddfe93430b23f3ec2d5",
      result_plaintext: "Lovecode=01234&IsExist=N",
      check_code: "D41DEA8D3F20A483DA523F954AEE6FE1807FCEB3A163ECA67A942C9890DFC669"
    }
  end
end

RSpec.configure { |config| config.include EzPayHelpers }
