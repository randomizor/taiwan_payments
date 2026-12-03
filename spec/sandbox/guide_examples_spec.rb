# frozen_string_literal: true

require "cgi/escape"
require "net/http"
require "tmpdir"

# Runs the guide site's networked examples against ECPay's stage environment,
# in the order a reader would. Skipped unless TAIWAN_PAYMENTS_SANDBOX is set:
#
#   TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox
RSpec.describe "guide site examples on ECPay's stage environment", :sandbox do
  include GuideSiteExamples

  let(:today) { Time.now.getlocal("+08:00").strftime("%F") }
  let(:order_no) { "DEMO#{Time.now.to_i}#{rand(100..999)}" }

  describe "payments" do
    it "creates an order the way the checkout page says, then finds it unpaid" do
      Dir.mktmpdir do |directory|
        run_example(example_path("ecpay/checkout.shell.sh"), chdir: directory)
        html = File.read(File.join(directory, "checkout.html"))
        fields = html.scan(/<input type="hidden" name="([^"]+)" value="([^"]*)"/).to_h { |name, value| [name, CGI.unescapeHTML(value)] }
        created = fields.fetch("MerchantTradeNo")

        # The browser's part: posting the form brings up ECPay's payment page.
        page = Net::HTTP.post_form(URI(html[/action="([^"]+)"/, 1]), fields).body.force_encoding("UTF-8")
        expect(page).to include("<title>選擇支付方式")

        expect(run_example(example_path("ecpay/query.curl.sh"), created)).to match(/MerchantTradeNo=#{created}&.*TradeStatus=0&CheckMacValue=\h{64}/)
        expect(run_example(example_path("ecpay/query.ruby.rb"), created)).to start_with("#{created}: unpaid, NT$100")
        expect(run_example(example_path("ecpay/refund.curl.sh"), created, "2612031748190001", "100")).to include("RtnCode=0")
      end
    end

    it "shows a failure page, not an error status, for a wrong signature" do
      fields = TaiwanPayments::ECPay::PaymentClient.sandbox.checkout(order_no: order_no, amount: 100, description: "Test order",
        items: ["Oolong tea x1"], return_url: "https://example.com/webhooks/ecpay").fields.merge("CheckMacValue" => "0" * 64)

      response = Net::HTTP.post_form(URI("https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"), fields)

      expect(response.code).to eq("200")
      expect(response.body.force_encoding("UTF-8")).to include("<title>交易失敗", "CheckMacValue Error")
    end

    it "reports an order ECPay has never seen" do
      expect(run_example(example_path("ecpay/query.curl.sh"), order_no)).to include("TradeNo=&TradeStatus=10200047")
      expect(run_example(example_path("ecpay/query.ruby.rb"), order_no)).to eq("ECPay has no such order\n")
    end
  end

  describe "e-invoices" do
    it "issues, finds and credits an invoice with the curl examples, and is refused a void while the allowance stands" do
      invoice_no = run_example(example_path("ecpay-invoice/issue.curl.sh"), order_no)[/"InvoiceNo": "([A-Z]{2}\d{8})"/, 1]

      expect(invoice_no).not_to be_nil
      expect(run_example(example_path("ecpay-invoice/find.curl.sh"), order_no)).to include(%("IIS_Number": "#{invoice_no}"), %("IIS_Remain_Allowance_Amt": 1050))
      expect(run_example(example_path("ecpay-invoice/allowance.curl.sh"), invoice_no, today)).to include(%("IA_Remain_Allowance_Amt": 1000))
      expect(run_example(example_path("ecpay-invoice/void.curl.sh"), invoice_no, today)).to include(%("RtnCode": 5070450))
    end

    it "voids a fresh invoice with the curl example" do
      invoice_no = run_example(example_path("ecpay-invoice/issue.curl.sh"), order_no)[/"InvoiceNo": "([A-Z]{2}\d{8})"/, 1]

      expect(run_example(example_path("ecpay-invoice/void.curl.sh"), invoice_no, today)).to include(%("RtnCode": 1))
    end

    it "issues, credits, voids and finds with the Ruby examples" do
      invoice_no = run_example(example_path("ecpay-invoice/issue.ruby.rb"), order_no)[/\AIssued ([A-Z]{2}\d{8}) on #{today}/, 1]

      expect(invoice_no).not_to be_nil
      expect(run_example(example_path("ecpay-invoice/allowance.ruby.rb"), invoice_no, today)).to match(/\AAllowance \d+, NT\$1000 left to credit/)
      expect(run_example(example_path("ecpay-invoice/find.ruby.rb"), order_no)).to eq("#{invoice_no}: NT$1050, valid, NT$1000 left to credit\n")

      voided_order = "#{order_no}V"
      voided = run_example(example_path("ecpay-invoice/issue.ruby.rb"), voided_order)[/\AIssued ([A-Z]{2}\d{8})/, 1]
      expect(run_example(example_path("ecpay-invoice/void.ruby.rb"), voided, today)).to eq("Voided #{voided}\n")
      expect(run_example(example_path("ecpay-invoice/find.ruby.rb"), voided_order)).to start_with("#{voided}: NT$1050, voided")
    end

    it "reports an invoice ECPay has never seen" do
      expect(run_example(example_path("ecpay-invoice/find.curl.sh"), order_no)).to include(%("RtnCode": 2))
      expect(run_example(example_path("ecpay-invoice/find.ruby.rb"), order_no)).to eq("ECPay has no invoice for this order\n")
    end
  end
end
