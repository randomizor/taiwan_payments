# frozen_string_literal: true

RSpec.describe TaiwanPayments::EzPay::AesCipher do
  let(:keys) { ezpay_keys }
  let(:check_keys) { ezpay_check_keys }

  def pkcs7_encrypt(plaintext, keys)
    cipher = OpenSSL::Cipher.new("aes-256-cbc").encrypt
    cipher.key = keys[:hash_key]
    cipher.iv = keys[:hash_iv]
    (cipher.update(plaintext) + cipher.final).unpack1("H*")
  end

  describe ".encrypt" do
    it "reproduces the PostData_ in ezPay's manual" do
      vector = manual_issue_vector

      expect(described_class.encrypt(vector[:params], **keys)).to eq(vector[:post_data])
    end

    it "reproduces the mobile barcode check in ezPay's manual" do
      vector = manual_barcode_check_vector

      expect(described_class.encrypt(vector[:plaintext], **check_keys)).to eq(vector[:post_data])
    end

    # The sample that tells the two paddings apart: 35 bytes of plaintext in
    # 64 bytes of ciphertext. Ordinary PKCS7 would have stopped at 48.
    it "reproduces the donation code check in ezPay's manual, which only a 32-byte padding block explains" do
      vector = manual_donation_code_check_vector

      expect(described_class.encrypt(vector[:plaintext], **check_keys)).to eq(vector[:post_data])
      expect(pkcs7_encrypt(vector[:plaintext], check_keys)).not_to eq(vector[:post_data])
      expect(pkcs7_encrypt(vector[:plaintext], check_keys).length).to eq(96)
    end

    it "always fills whole 32-byte blocks, adding a full one to data that already fits" do
      (1..96).each do |length|
        hex = described_class.encrypt("a" * length, **keys)

        expect(hex.length % 64).to eq(0), "#{length} bytes became #{hex.length / 2}"
        expect(hex.length / 2).to eq(((length / 32) + 1) * 32)
      end
    end

    it "differs from ordinary PKCS7 for half of all lengths, and matches it for the rest" do
      same, different = (1..64).partition { |length| described_class.encrypt("a" * length, **keys) == pkcs7_encrypt("a" * length, keys) }

      expect(same).to eq((16..31).to_a + (48..63).to_a)
      expect(different.size).to eq(32)
    end

    it "encrypts a String as it stands and a Hash as a PHP query string" do
      expect(described_class.decrypt(described_class.encrypt("a=1&b=2", **keys), **keys)).to eq("a=1&b=2")
      expect(described_class.decrypt(described_class.encrypt({"ItemName" => "烏龍茶|運費", "Email" => "a+b@example.com"}, **keys), **keys))
        .to eq("ItemName=%E7%83%8F%E9%BE%8D%E8%8C%B6%7C%E9%81%8B%E8%B2%BB&Email=a%2Bb%40example.com")
    end

    it "produces lowercase hex" do
      expect(described_class.encrypt({"Long" => "x" * 500}, **keys)).to match(/\A[0-9a-f]+\z/)
    end
  end

  describe ".decrypt" do
    it "reads the PostData_ in ezPay's manual" do
      vector = manual_issue_vector

      expect(TaiwanPayments::PhpCompat.parse_query(described_class.decrypt(vector[:post_data], **keys))).to eq(vector[:params])
    end

    # Both answers are padded past 16 bytes (27 and 8 short of a 32-byte
    # block), so the first proves that ezPay answers with the wide padding.
    it "reads the answers ezPay's manual prints for the barcode and donation code checks" do
      barcode = manual_barcode_check_vector
      donation = manual_donation_code_check_vector

      expect(described_class.decrypt(barcode[:result], **check_keys)).to eq(barcode[:result_plaintext])
      expect(described_class.decrypt(donation[:result], **check_keys)).to eq(donation[:result_plaintext])
    end

    it "also reads data padded the ordinary way" do
      (1..64).each do |length|
        expect(described_class.decrypt(pkcs7_encrypt("a" * length, keys), **keys)).to eq("a" * length)
      end
    end

    it "returns UTF-8 and ignores whitespace around the hex" do
      plaintext = described_class.decrypt("  #{described_class.encrypt("BuyerName=王大品", **keys)}\n", **keys)

      expect(plaintext).to eq("BuyerName=王大品")
      expect(plaintext.encoding).to eq(Encoding::UTF_8)
    end

    it "raises DecryptionError under the wrong key, in three languages" do
      expect { described_class.decrypt(manual_issue_vector[:post_data], hash_key: "0" * 32, hash_iv: keys[:hash_iv]) }
        .to raise_error(TaiwanPayments::DecryptionError, /could not decrypt ezPay data .*check hash_key and hash_iv/) { |error|
          expect(error.message_zh).to include("無法解密 ezPay 資料")
          expect(error.message_ja).to include("ezPay のデータを復号できませんでした")
        }
    end

    it "raises DecryptionError for input that is not ciphertext" do
      ["", nil, "not hex at all!", "abc", "ab" * 15, "zz" * 16].each do |garbage|
        expect { described_class.decrypt(garbage, **keys) }.to raise_error(TaiwanPayments::DecryptionError)
      end
    end
  end
end
