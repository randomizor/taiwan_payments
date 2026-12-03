# frozen_string_literal: true

RSpec.describe TaiwanPayments::HostedForm do
  subject(:form) do
    described_class.new(action_url: "https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5",
      fields: {"MerchantID" => 3002607, :ItemName => %(Tea "Oolong" <1kg> & 'more')})
  end

  it "normalises fields to strings and freezes them" do
    expect(form.fields).to eq("MerchantID" => "3002607", "ItemName" => %(Tea "Oolong" <1kg> & 'more'))
    expect(form.fields).to be_frozen
    expect(form.http_method).to eq("post")
  end

  it "exposes a plain hash for JSON APIs and SPAs" do
    expect(form.to_h).to eq(action_url: form.action_url, fields: form.fields, http_method: "post")
  end

  describe "#to_html" do
    it "renders one hidden input per field with HTML escaped" do
      html = form.to_html

      expect(html).to include(%(<form id="taiwan-payments-form" method="post" action="https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5" accept-charset="UTF-8">))
      expect(html).to include(%(<input type="hidden" name="MerchantID" value="3002607">))
      expect(html).to include(%(name="ItemName" value="Tea &quot;Oolong&quot; &lt;1kg&gt; &amp; &#39;more&#39;"))
    end

    it "auto-submits by default, with a button for browsers without JavaScript" do
      html = form.to_html

      expect(html).to include("<script>HTMLFormElement.prototype.submit.call(document.currentScript.previousElementSibling);</script>")
      expect(html).to include("<noscript><button type=\"submit\">Continue to payment</button></noscript>")
      expect(html.index("</form>")).to be < html.index("<script>")
    end

    it "adds the CSP nonce to the script" do
      expect(form.to_html(nonce: "r4nd0m")).to include(%(<script nonce="r4nd0m">))
    end

    it "renders only a visible button when auto_submit is off" do
      html = form.to_html(auto_submit: false, submit_text: "前往付款")

      expect(html).not_to include("<script")
      expect(html).not_to include("<noscript>")
      expect(html).to include(%(<button type="submit">前往付款</button>))
    end

    it "never interpolates caller values into JavaScript" do
      html = form.to_html(id: 'x");alert(1);//', nonce: '"><script>alert(2)</script>')

      expect(html).not_to include("alert(1);//\")")
      expect(html).not_to include("<script>alert(2)")
      expect(html.scan("<script").size).to eq(1)
    end

    it "escapes a hostile action URL" do
      html = described_class.new(action_url: 'https://x.test/"><script>alert(1)</script>', fields: {}).to_html(auto_submit: false)

      expect(html).not_to include("<script>")
    end
  end
end
