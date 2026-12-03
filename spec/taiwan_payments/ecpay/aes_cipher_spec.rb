# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::AesCipher do
  # Published at https://developers.ecpay.com.tw/22160/
  let(:keys) { {hash_key: "ejCk326UnaZWKisg", hash_iv: "q9jcZX8Ib9LM8wYk"} }
  let(:official_plain) { {"Name" => "Test", "ID" => "A123456789"} }
  let(:official_cipher) { "uvI4yrErM37XNQkXGAgRgJAgHn2t72jahaMZzYhWL1HmvH4WV18VJDP2i9pTbC+tby5nxVExLLFyAkbjbS2Dvg==" }

  it "reproduces the ciphertext in ECPay's documentation" do
    expect(described_class.encrypt(official_plain, **keys)).to eq(official_cipher)
  end

  it "decrypts the documented ciphertext" do
    expect(described_class.decrypt(official_cipher, **keys)).to eq(official_plain)
  end

  it "round-trips nested data, Chinese text and characters that need escaping" do
    data = {
      "CustomerName" => "王小明", "CarrierNum" => "/ABC+123", "Note" => "a b&c=d%e~!*'()",
      "Items" => [{"ItemName" => "烏龍茶 (高山)", "ItemPrice" => 34.9, "ItemCount" => 2}], "Empty" => "", "Nothing" => nil
    }

    expect(described_class.decrypt(described_class.encrypt(data, **keys), **keys)).to eq(data)
  end

  it "produces single-line Base64, which is what the JSON envelope carries" do
    cipher = described_class.encrypt({"Long" => "x" * 500}, **keys)

    expect(cipher).not_to include("\n")
    expect(cipher).to match(%r{\A[A-Za-z0-9+/]+=*\z})
  end

  it "decrypts data whose plaintext was encoded the .NET way" do
    # ECPay's servers escape with lowercase hex and leave !*() bare.
    dotnet_plaintext = "%7b%22RtnMsg%22%3a%22%e9%96%8b%e7%ab%8b+(ok)!%22%7d"
    cipher = OpenSSL::Cipher.new("aes-128-cbc").encrypt.tap do |aes|
      aes.key = keys[:hash_key]
      aes.iv = keys[:hash_iv]
    end
    ciphertext = [cipher.update(dotnet_plaintext) + cipher.final].pack("m0")

    expect(described_class.decrypt(ciphertext, **keys)).to eq("RtnMsg" => "開立 (ok)!")
  end

  describe "failures" do
    it "raises DecryptionError under the wrong key" do
      expect { described_class.decrypt(official_cipher, hash_key: "0123456789abcdef", hash_iv: keys[:hash_iv]) }
        .to raise_error(TaiwanPayments::DecryptionError, /check hash_key and hash_iv/)
    end

    it "raises DecryptionError for input that is not ciphertext" do
      ["", nil, "not base64 at all!", "QUJD"].each do |garbage|
        expect { described_class.decrypt(garbage, **keys) }.to raise_error(TaiwanPayments::DecryptionError)
      end
    end

    it "raises DecryptionError when the plaintext is not JSON" do
      cipher = OpenSSL::Cipher.new("aes-128-cbc").encrypt.tap do |aes|
        aes.key = keys[:hash_key]
        aes.iv = keys[:hash_iv]
      end
      ciphertext = [cipher.update("plain text") + cipher.final].pack("m0")

      expect { described_class.decrypt(ciphertext, **keys) }.to raise_error(TaiwanPayments::DecryptionError)
    end

    it "explains the failure in Chinese too" do
      expect { described_class.decrypt("QUJD", **keys) }.to raise_error { |error| expect(error.message_zh).to include("無法解密綠界資料") }
    end
  end
end
