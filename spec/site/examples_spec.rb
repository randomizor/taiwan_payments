# frozen_string_literal: true

require "cgi/escape"
require "json"
require "net/http"
require "tmpdir"

# Every piece of code on the guide site is a file under site/examples, and
# this is where those files are run. An example that stops working fails the
# build instead of misleading a reader. Examples that call ECPay are run by
# spec/sandbox/guide_examples_spec.rb.
RSpec.describe "guide site examples" do
  include GuideSiteExamples

  payment_keys = {hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs"}
  invoice_keys = {hash_key: "ejCk326UnaZWKisg", hash_iv: "q9jcZX8Ib9LM8wYk"}
  let(:payments) { TaiwanPayments::ECPay::PaymentClient.sandbox }
  let(:invoices) { TaiwanPayments::ECPay::InvoiceClient.sandbox }

  describe "that need no network" do
    # ecpay/callback has an expected output too, but needs an endpoint to post to.
    (Dir[File.join(GuideSiteExamples::EXAMPLES, "**", "*.out")].sort - [File.join(GuideSiteExamples::EXAMPLES, "ecpay", "callback.out")]).each do |expected|
      base = expected.delete_suffix(".out")

      GuideSiteExamples.runnable("#{base.delete_prefix("#{GuideSiteExamples::EXAMPLES}/")}.*.*").each do |file|
        it "#{file.delete_prefix("#{GuideSiteExamples::EXAMPLES}/")} prints the documented output" do
          expect(run_example(file)).to eq(File.read(expected))
        end
      end
    end
  end

  describe "ecpay/check_mac_value" do
    # ECPay's published vector has no "!", "*", "(", ")", "~" or "'" in it, and
    # those are exactly the characters each language's encoder treats
    # differently. Swap one value for a string that has them all and compare
    # with the gem, whose encoding was checked against ECPay itself.
    awkward = "It's (new)! 50% *off* ~now~ a+b&c=d #1 <tea> 烏龍茶"

    GuideSiteExamples.runnable("ecpay/check_mac_value.*.*").each do |file|
      it "#{File.basename(file)} agrees with the gem on characters the published vector does not exercise" do
        expected = TaiwanPayments::ECPay::CheckMacValue.generate({
          "MerchantID" => "3002607", "MerchantTradeNo" => "ecpay20230312153023", "MerchantTradeDate" => "2023/03/12 15:30:23",
          "PaymentType" => "aio", "TotalAmount" => 30_000, "TradeDesc" => "促銷方案", "ItemName" => awkward,
          "ReturnURL" => "https://www.ecpay.com.tw/receive.php", "ChoosePayment" => "ALL", "EncryptType" => 1
        }, **payment_keys)
        # PHP is the one example that writes the value in single quotes.
        literal = (File.extname(file) == ".php") ? awkward.gsub("'") { "\\'" } : awkward
        source = File.read(file)
        expect(source).to include("Apple iphone 15")

        Dir.mktmpdir do |directory|
          copy = File.join(directory, File.basename(file))
          File.write(copy, source.sub("Apple iphone 15") { literal })

          expect(run_example(copy).strip).to eq(expected)
        end
      end
    end

    it "walks through the published vector one step at a time" do
      sorted, wrapped, encoded, result = %w[sorted.txt wrapped.txt encoded.txt out].map { |suffix| read_example("ecpay/check_mac_value.#{suffix}").chomp }
      names = sorted.split("&").map { |pair| pair.split("=").first }

      expect(names).to eq(names.sort_by(&:downcase))
      expect(wrapped).to eq("HashKey=#{payment_keys[:hash_key]}&#{sorted}&HashIV=#{payment_keys[:hash_iv]}")
      expect(TaiwanPayments::PhpCompat.urldecode(encoded)).to eq(wrapped.downcase)
      expect(Digest::SHA256.hexdigest(encoded).upcase).to eq(result)
      expect(TaiwanPayments::ECPay::CheckMacValue.sign(sorted, **payment_keys)).to eq(result)
    end
  end

  describe "ecpay/checkout" do
    GuideSiteExamples.runnable("ecpay/checkout.*.*").each do |file|
      it "#{File.basename(file)} writes a form that carries a valid signature" do
        Dir.mktmpdir do |directory|
          expect(run_example(file, chdir: directory)).to match(/\AWrote checkout\.html for order DEMO\d+\./)

          html = File.read(File.join(directory, "checkout.html"))
          fields = html.scan(/<input type="hidden" name="([^"]+)" value="([^"]*)"/).to_h { |name, value| [name, CGI.unescapeHTML(value)] }

          expect(html).to include(%(action="https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"))
          expect(fields).to include("MerchantID" => "3002607", "TotalAmount" => "100", "PaymentType" => "aio", "EncryptType" => "1")
          expect(TaiwanPayments::ECPay::CheckMacValue.valid?(fields, **payment_keys)).to be(true)
        end
      end
    end
  end

  describe "ecpay/callback" do
    # The endpoint runs the handler from the Callbacks page in its own process.
    around do |example|
      endpoint = [RbConfig.ruby, "-I", File.join(GuideSiteExamples::ROOT, "lib"), File.join(__dir__, "callback_endpoint.rb"), example_path("ecpay/receive.ruby.rb")]
      IO.popen(endpoint) do |io|
        @url = "http://127.0.0.1:#{Integer(io.gets)}/webhooks/ecpay/payment"
        WebMock.disable_net_connect!(allow_localhost: true)
        example.run
      ensure
        WebMock.disable_net_connect!
        Process.kill("TERM", io.pid)
      end
    end

    GuideSiteExamples.runnable("ecpay/callback.*.*").each do |file|
      it "#{File.basename(file)} is acknowledged by the handler the guide shows" do
        expect(run_example(file, @url)).to eq(read_example("ecpay/callback.out"))
      end
    end

    it "is refused by that handler once a field has been changed" do
      genuine = fields_from("ecpay/callback.fields.txt")

      expect(Net::HTTP.post_form(URI(@url), genuine).body).to eq("1|OK")
      expect(Net::HTTP.post_form(URI(@url), genuine.merge("TradeAmt" => "1")).code).to eq("400")
    end
  end

  describe "newebpay/trade_info" do
    it "prints the TradeInfo and TradeSha that NewebPay's manual prints" do
      trade_info, trade_sha, plaintext = read_example("newebpay/trade_info.out").lines(chomp: true)

      expect([trade_info, trade_sha]).to eq(manual_checkout_vector.values_at(:trade_info, :trade_sha))
      expect(TaiwanPayments::PhpCompat.parse_query(plaintext)).to eq(manual_checkout_vector[:params])
    end

    # NewebPay pads what it sends to a 32-byte block. Whenever that leaves
    # more than 16 bytes of padding, about half the time, a library's own
    # unpadding refuses it, so each example has to take the padding off itself.
    padded_to_32 = lambda do |plaintext|
      cipher = OpenSSL::Cipher.new("aes-256-cbc").encrypt
      cipher.key = NewebPayHelpers::MANUAL_CREDENTIALS[:hash_key]
      cipher.iv = NewebPayHelpers::MANUAL_CREDENTIALS[:hash_iv]
      cipher.padding = 0
      pad = 32 - (plaintext.bytesize % 32)
      (cipher.update(plaintext + (pad.chr * pad)) + cipher.final).unpack1("H*")
    end

    GuideSiteExamples.runnable("newebpay/trade_info.*.*").each do |file|
      it "#{File.basename(file)} reads the callback printed in NewebPay's manual" do
        printed = run_example(file, manual_notification_vector[:params]["TradeInfo"])

        expect(printed.lines(chomp: true).last).to eq(manual_notification_vector[:plaintext])
      end

      it "#{File.basename(file)} reads a TradeInfo that carries more than 16 bytes of padding" do
        plaintext = "Status=SUCCESS&MerchantOrderNo=ORD1001&Amt=30"
        expect(32 - (plaintext.bytesize % 32)).to eq(19)

        expect(run_example(file, padded_to_32.call(plaintext)).lines(chomp: true).last).to eq(plaintext)
      end

      it "#{File.basename(file)} reads a TradeInfo that carries a whole 32 bytes of padding" do
        plaintext = "Status=SUCCESS&MerchantOrderNo=ORD1001&Amt=30&ItemDesc=test+tea+"
        expect(plaintext.bytesize).to eq(64)

        expect(run_example(file, padded_to_32.call(plaintext)).lines(chomp: true).last).to eq(plaintext)
      end
    end
  end

  describe "ezpay/post_data" do
    it "prints the PostData_ and CheckCode that ezPay's manual prints" do
      post_data, check_code, plaintext = read_example("ezpay/post_data.out").lines(chomp: true)

      expect(post_data).to eq(manual_issue_vector[:post_data])
      expect(check_code).to eq(manual_check_code_vector[:check_code])
      expect(TaiwanPayments::PhpCompat.parse_query(plaintext)).to eq(manual_issue_vector[:params])
    end

    GuideSiteExamples.runnable("ezpay/post_data.*.*").each do |file|
      # ezPay pads to a 32-byte block, and a library's own unpadding refuses
      # more than 16 bytes of it, so each example takes the padding off itself.
      it "#{File.basename(file)} reads a PostData_ that carries more than 16 bytes of padding" do
        plaintext = "TimeStamp=1589511440&LoveCode=01234"
        expect(32 - (plaintext.bytesize % 32)).to eq(29)

        expect(run_example(file, TaiwanPayments::EzPay::AesCipher.encrypt(plaintext, **ezpay_keys)).lines(chomp: true).last).to eq(plaintext)
      end

      it "#{File.basename(file)} reads a PostData_ that carries a whole 32 bytes of padding" do
        plaintext = "RespondType=JSON&Version=1.0&TimeStamp=1589261733&InvoiceNumber="
        expect(plaintext.bytesize).to eq(64)

        expect(run_example(file, TaiwanPayments::EzPay::AesCipher.encrypt(plaintext, **ezpay_keys)).lines(chomp: true).last).to eq(plaintext)
      end

      it "#{File.basename(file)} reads a PostData_ padded the ordinary way, as some integrations send it" do
        plaintext = "TimeStamp=1589511440&LoveCode=01234"
        ordinary = TaiwanPayments::HexAes.encrypt(plaintext, **ezpay_keys)
        expect(ordinary).not_to eq(TaiwanPayments::EzPay::AesCipher.encrypt(plaintext, **ezpay_keys))

        expect(run_example(file, ordinary).lines(chomp: true).last).to eq(plaintext)
      end
    end
  end

  describe "sample messages" do
    it "shows a card callback that verifies and reads as paid" do
      notification = payments.notification(fields_from("ecpay/callback.fields.txt"))

      expect(notification).to be_paid
      expect([notification.order_no, notification.amount, notification.trade_no]).to eq(["ORD1001", 1200, "2612031748190001"])
    end

    it "sends the same fields from the curl example as the sample shows" do
      sent = read_example("ecpay/callback.curl.sh")[/^PARAMS="(.*?)"$/m, 1]

      expect(sent.lines(chomp: true)).to eq(read_example("ecpay/callback.fields.txt").lines(chomp: true).grep_v(/\ACheckMacValue=/))
    end

    it "shows payment code callbacks that verify and read as awaiting payment" do
      atm = payments.notification(fields_from("ecpay/callback_atm.fields.txt"))
      store = payments.notification(fields_from("ecpay/callback_cvs.fields.txt"))

      expect([atm, store]).to all(be_awaiting_payment)
      expect(atm.payment_instructions.virtual_account).to eq("5219111811417485")
      expect(store.payment_instructions.payment_no).to eq("LLL22251222")
    end

    it "shows a query answer that ECPay signed" do
      stub_request(:post, "https://payment-stage.ecpay.com.tw/Cashier/QueryTradeInfo/V5").to_return(body: read_example("ecpay/query.response.txt"))

      trade = payments.query(order_no: "DEMO1796296724")

      expect([trade.status, trade.amount, trade.trade_no]).to eq([:unpaid, 100, "2612031918453975"])
    end

    it "shows a refund answer that is a refusal" do
      stub_request(:post, "https://payment-stage.ecpay.com.tw/CreditDetail/DoAction").to_return(body: read_example("ecpay/refund.response.txt"))

      expect { payments.refund(order_no: "DEMO1796296724", trade_no: "2612031748190001", amount: 100) }
        .to raise_error(TaiwanPayments::ApiError, /訂單不存在/)
    end

    it "shows an e-invoice request whose Data decrypts to the fields beside it" do
      request = read_example("ecpay-invoice/issue.request.json")

      expect(JSON.parse(request)).to include("MerchantID" => "2000132", "RqHeader" => {"Timestamp" => an_instance_of(Integer)})
      expect(TaiwanPayments::Testing.ecpay_invoice_request(invoices, request)).to eq(JSON.parse(read_example("ecpay-invoice/issue.data.json")))
    end

    it "shows an e-invoice answer whose Data decrypts to the result beside it" do
      answer = JSON.parse(read_example("ecpay-invoice/issue.response.json"))

      expect(answer).to include("TransCode" => 1)
      expect(TaiwanPayments::ECPay::AesCipher.decrypt(answer.fetch("Data"), **invoice_keys)).to eq(JSON.parse(read_example("ecpay-invoice/issue.result.json")))
    end

    it "shows the answer to a wrong key as the gem reports it" do
      stub_request(:post, "https://einvoice-stage.ecpay.com.tw/B2CInvoice/GetIssue").to_return(body: read_example("ecpay-invoice/error.response.json"))

      expect { invoices.find(order_no: "ORD1001") }.to raise_error(TaiwanPayments::ApiError) { |error| expect(error.code).to eq("T110") }
    end

    it "shows an ezPay answer that carries the CheckCode its example computes, with its Result beside it" do
      answer = read_example("ezpay/issue.response.json")
      stub_request(:post, "#{EzPayHelpers::HOST}/Api/invoice_issue").to_return(body: answer)

      result = ezpay_client.issue(TaiwanPayments::Invoice.new(order_no: "201409170000001", buyer: {email: "buyer@example.com"},
        items: [{name: "Tea", unit_price: 500}]))

      expect(result).to have_attributes(invoice_no: "AB10000001", random_number: "0142", issued_at: Time.new(2014, 6, 13, 13, 54, 16, "+08:00"))
      expect(result.raw["CheckCode"]).to eq(read_example("ezpay/post_data.out").lines(chomp: true)[1])
      expect(JSON.parse(JSON.parse(answer).fetch("Result"))).to eq(JSON.parse(read_example("ezpay/issue.result.json")))
    end

    it "shows an ezPay refusal as the gem reports it" do
      stub_request(:post, "#{EzPayHelpers::HOST}/Api/invoice_issue").to_return(body: read_example("ezpay/error.response.json"))
      invoice = TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"}, items: [{name: "Tea", unit_price: 500}])

      expect { ezpay_client.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error| expect(error.code).to eq("LIB10003") }
    end

    it "contains only JSON that parses" do
      Dir[File.join(GuideSiteExamples::EXAMPLES, "**", "*.json")].each do |file|
        expect { JSON.parse(File.read(file)) }.not_to raise_error, "#{file} is not valid JSON"
      end
    end
  end

  it "shows every example file on some page" do
    pages = Dir[File.join(GuideSiteExamples::ROOT, "site", "content", "en", "**", "*.md")].map { |page| File.read(page) }.join("\n")
    shown = pages.scan(/^\{\{(example|file) ([^}]+)\}\}$/)
    files = Dir[File.join(GuideSiteExamples::EXAMPLES, "**", "*")].select { |file| File.file?(file) }.map { |file| file.delete_prefix("#{GuideSiteExamples::EXAMPLES}/") }

    unused = files.reject do |file|
      shown.any? { |directive, name| (directive == "file") ? file == name : file.match?(/\A#{Regexp.escape(name)}\.(?:\w+\.\w+|out)\z/) }
    end

    expect(unused).to eq([])
  end
end
