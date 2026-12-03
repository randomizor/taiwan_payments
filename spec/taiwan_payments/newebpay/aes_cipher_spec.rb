# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::AesCipher do
  let(:keys) { newebpay_keys }

  def raw_encrypt(padded)
    cipher = OpenSSL::Cipher.new("aes-256-cbc").encrypt
    cipher.key = keys[:hash_key]
    cipher.iv = keys[:hash_iv]
    cipher.padding = 0
    (cipher.update(padded) + cipher.final).unpack1("H*")
  end

  it "reproduces the TradeInfo in NewebPay's manual" do
    expect(described_class.encrypt(manual_checkout_vector[:params], **keys)).to eq(manual_checkout_vector[:trade_info])
  end

  it "decrypts the callback in NewebPay's manual" do
    vector = manual_notification_vector

    expect(described_class.decrypt(vector[:params]["TradeInfo"], **keys)).to eq(vector[:plaintext])
  end

  it "encrypts a String as it stands, which the e-wallet API needs for its JSON" do
    json = '{"MerchantOrderNo":"A1","Amount":"1"}'

    expect(described_class.decrypt(described_class.encrypt(json, **keys), **keys)).to eq(json)
  end

  it "round-trips Chinese text and characters that need escaping" do
    params = {"ItemDesc" => "烏龍茶 (高山) x2", "Email" => "a+b@example.com", "Note" => "a&b=c%d~!*'"}
    plaintext = described_class.decrypt(described_class.encrypt(params, **keys), **keys)

    expect(plaintext.encoding).to eq(Encoding::UTF_8)
    expect(TaiwanPayments::PhpCompat.parse_query(plaintext)).to eq(params)
  end

  it "produces lowercase hex in whole AES blocks" do
    cipher = described_class.encrypt({"Long" => "x" * 500}, **keys)

    expect(cipher).to match(/\A[0-9a-f]+\z/)
    expect(cipher.length % 32).to eq(0)
  end

  # NewebPay's own plugins pad the way its early samples did, to a 32-byte
  # block. OpenSSL's PKCS7 unpadding rejects that, which is why it is done by hand.
  it "decrypts data padded to a 32-byte block, as NewebPay's own plugins produce" do
    plaintext = "Status=SUCCESS"
    pad = 32 - (plaintext.bytesize % 32)

    expect(pad).to be > 16
    expect(described_class.decrypt(raw_encrypt(plaintext + (pad.chr * pad)), **keys)).to eq(plaintext)
  end

  # A round trip through our own encrypt never produces a pad above 16, so
  # only data padded NewebPay's way can prove this.
  it "decrypts every length of data padded to a 32-byte block" do
    (1..64).each do |length|
      plaintext = "a" * length
      pad = 32 - (length % 32)

      expect(described_class.decrypt(raw_encrypt(plaintext + (pad.chr * pad)), **keys)).to eq(plaintext)
    end
  end

  it "decrypts a full block of padding" do
    plaintext = "x" * 16

    expect(described_class.decrypt(described_class.encrypt(plaintext, **keys), **keys)).to eq(plaintext)
    expect(described_class.decrypt(raw_encrypt(("x" * 32) + (32.chr * 32)), **keys)).to eq("x" * 32)
  end

  it "ignores whitespace around the hex, as left by copying it out of a log" do
    expect(described_class.decrypt("  #{manual_checkout_vector[:trade_info]}\n", **keys)).to start_with("MerchantID=MS127874575")
  end

  describe "failures" do
    it "raises DecryptionError under the wrong key" do
      expect { described_class.decrypt(manual_checkout_vector[:trade_info], hash_key: "0" * 32, hash_iv: keys[:hash_iv]) }
        .to raise_error(TaiwanPayments::DecryptionError, /check hash_key and hash_iv/)
    end

    it "raises DecryptionError for input that is not ciphertext" do
      ["", nil, "not hex at all!", "abc", "ab" * 15, "zz" * 16].each do |garbage|
        expect { described_class.decrypt(garbage, **keys) }.to raise_error(TaiwanPayments::DecryptionError)
      end
    end

    it "raises DecryptionError when the padding is not uniform, longer than the data or zero" do
      [("x" * 14) + "\x03\x02", ("x" * 15) + 32.chr, ("x" * 15) + "\x00", ("x" * 15) + 33.chr].each do |padded|
        expect { described_class.decrypt(raw_encrypt(padded.b), **keys) }.to raise_error(TaiwanPayments::DecryptionError, /invalid padding/)
      end
    end

    it "explains the failure in Chinese and Japanese too" do
      expect { described_class.decrypt("abc", **keys) }.to raise_error do |error|
        expect(error.message_zh).to include("無法解密藍新金流資料")
        expect(error.message_ja).to include("NewebPay のデータを復号できませんでした")
      end
    end
  end
end
