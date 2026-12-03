# frozen_string_literal: true

RSpec.describe TaiwanPayments::EzPay::Signature do
  let(:keys) { ezpay_keys }
  let(:check_keys) { ezpay_check_keys }
  let(:invoice) { manual_check_code_vector[:fields] }

  describe ".check_code" do
    it "reproduces the CheckCode in ezPay's manual" do
      expect(described_class.check_code(invoice, **keys)).to eq(manual_check_code_vector[:check_code])
    end

    it "reads the five signed fields whatever else is present, in any order, with symbol or string keys and any types" do
      answer = {RandomNum: "0142", CreateTime: "2014-06-13 13:54:16", TotalAmt: 500, InvoiceNumber: "UY25000014",
                MerchantOrderNo: "201409170000001", InvoiceTransNo: "14061313541640927", MerchantID: 3_622_183}

      expect(described_class.check_code(answer, **keys)).to eq(manual_check_code_vector[:check_code])
    end

    it "changes with each signed field and with either key" do
      original = described_class.check_code(invoice, **keys)

      described_class::INVOICE_FIELDS.each do |field|
        expect(described_class.check_code(invoice.merge(field => "1"), **keys)).not_to eq(original), "#{field} is not signed"
      end
      expect(described_class.check_code(invoice, **keys, hash_key: "0" * 32)).not_to eq(original)
      expect(described_class.check_code(invoice, **keys, hash_iv: "0" * 16)).not_to eq(original)
    end

    it "does not sign the invoice number" do
      expect(described_class.check_code(invoice.merge("InvoiceNumber" => "AB12345678"), **keys)).to eq(manual_check_code_vector[:check_code])
    end

    it "signs a missing field as an empty value" do
      text = "HashIV=1234567891234567&InvoiceTransNo=14061313541640927&MerchantID=3622183&MerchantOrderNo=201409170000001" \
        "&RandomNum=&TotalAmt=500&HashKey=abcdefghijklmnopqrstuvwxyzabcdef"

      expect(described_class.check_code(invoice.except("RandomNum"), **keys)).to eq(Digest::SHA256.hexdigest(text).upcase)
    end
  end

  describe ".check_value" do
    it "reproduces the CheckValue of both checks in ezPay's manual" do
      [manual_barcode_check_vector, manual_donation_code_check_vector].each do |vector|
        expect(described_class.check_value(vector[:post_data], **check_keys)).to eq(vector[:check_value])
      end
    end
  end

  describe ".result_check_code" do
    it "reproduces the CheckCode of both answers in ezPay's manual" do
      [manual_barcode_check_vector, manual_donation_code_check_vector].each do |vector|
        expect(described_class.result_check_code(vector[:result], **check_keys)).to eq(vector[:check_code])
      end
    end

    it "is not the CheckValue of the same text: the key and the IV change places" do
      result = manual_barcode_check_vector[:result]

      expect(described_class.result_check_code(result, **check_keys)).not_to eq(described_class.check_value(result, **check_keys))
    end
  end

  describe ".matches?" do
    it "compares without regard to case" do
      expect(described_class.matches?("ABC123", "abc123")).to be(true)
    end

    it "rejects a different, missing or empty value" do
      expect(described_class.matches?("ABC123", "ABC124")).to be(false)
      expect(described_class.matches?("ABC123", nil)).to be(false)
      expect(described_class.matches?("ABC123", "")).to be(false)
    end
  end
end
