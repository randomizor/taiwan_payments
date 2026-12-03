# frozen_string_literal: true

require "open3"
require "rbconfig"

# Each example starts a fresh Ruby, because whether Rails is loaded is a
# property of the whole process and this suite loads Rails for other specs.
RSpec.describe "requiring the gem" do
  def run_ruby(script)
    output, status = Open3.capture2e(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-e", script)
    raise "ruby exited with #{status.exitstatus}:\n#{output}" unless status.success?

    output
  end

  it "needs nothing but the standard library, and loads no Rails code" do
    # Outside Bundler no gem from the Gemfile can be found, so a hidden
    # dependency would fail to load here.
    output = Bundler.with_unbundled_env do
      run_ruby(<<~RUBY)
        require "taiwan_payments"
        require "taiwan_payments/testing"
        client = TaiwanPayments::ECPay::PaymentClient.sandbox
        client.notification(TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "A1", amount: 1))
        invoice = TaiwanPayments::Invoice.new(order_no: "A1", buyer: {email: "a@example.com"}, items: [{name: "Tea", unit_price: 1}])
        TaiwanPayments::ECPay::InvoiceMapper.issue(invoice)
        print [defined?(Bundler), defined?(Rails), defined?(ActiveSupport), defined?(TaiwanPayments::Railtie)].inspect
      RUBY
    end

    expect(output).to eq("[nil, nil, nil, nil]")
  end

  it "loads the Railtie when Rails is already present" do
    output = run_ruby(<<~RUBY)
      require "bundler/setup"
      require "rails"
      require "taiwan_payments"
      print [TaiwanPayments::Railtie.superclass, defined?(TaiwanPayments::FormHelper), defined?(TaiwanPayments::Webhooks)].inspect
    RUBY

    expect(output).to eq('[Rails::Railtie, "constant", "constant"]')
  end
end
