# frozen_string_literal: true

require "rails_helper"
require "rails/generators"
require "generators/taiwan_payments/install/install_generator"

RSpec.describe TaiwanPayments::Generators::InstallGenerator, :rails do
  around do |example|
    Dir.mktmpdir("taiwan_payments_generator") do |directory|
      @destination = directory
      FileUtils.mkdir_p(File.join(directory, "config"))
      File.write(File.join(directory, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
      example.run
    end
  end

  after { TaiwanPayments.reset_configuration! }

  def generate(*arguments)
    output = StringIO.new
    original, $stdout = $stdout, output
    described_class.start(arguments, destination_root: @destination)
    output.string
  ensure
    $stdout = original
  end

  def generated(path)
    File.read(File.join(@destination, path))
  end

  it "creates an initializer that works out of the box with ECPay's test merchants" do
    generate

    load File.join(@destination, "config/initializers/taiwan_payments.rb")

    expect(TaiwanPayments.ecpay_payments).to have_attributes(env: :sandbox)
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("3002607")
    expect(TaiwanPayments.ecpay_invoices.credentials.merchant_id).to eq("2000132")
  end

  it "reads production keys from Rails credentials" do
    generate
    credentials = {ecpay: {payments: {merchant_id: "1111111", hash_key: "k" * 16, hash_iv: "i" * 16},
                           invoices: {merchant_id: "2222222", hash_key: "k" * 16, hash_iv: "i" * 16}}}
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("production"))
    allow(Rails.application).to receive(:credentials).and_return(credentials)

    load File.join(@destination, "config/initializers/taiwan_payments.rb")

    expect(TaiwanPayments.ecpay_payments).to have_attributes(env: :production)
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("1111111")
    expect(TaiwanPayments.ecpay_invoices.credentials.merchant_id).to eq("2222222")
  end

  it "creates a callback controller and routes ECPay to it" do
    generate

    controller = generated("app/controllers/webhooks/ecpay_controller.rb")
    expect(controller).to include("include TaiwanPayments::Webhooks", "ecpay_payment_notification", "render_ecpay_ack")
    expect { RubyVM::InstructionSequence.compile(controller) }.not_to raise_error
    expect(generated("config/routes.rb")).to include('post "webhooks/ecpay/payment", to: "webhooks/ecpay#payment"')
  end

  it "generates a controller that really handles a callback" do
    generate
    stub_const("ApplicationController", Class.new(ActionController::Base))
    load File.join(@destination, "app/controllers/webhooks/ecpay_controller.rb")
    TaiwanPayments.configure { |config| config.ecpay_payments = :sandbox }
    payload = TaiwanPayments::Testing.ecpay_payment_notification(TaiwanPayments.ecpay_payments, order_no: "ORD1", amount: 100)

    status, _headers, body = Webhooks::EcpayController.action(:payment).call(Rack::MockRequest.env_for("/", method: "POST", params: payload))

    expect(status).to eq(200)
    expect(body.each.to_a.join).to eq("1|OK")
  ensure
    Webhooks.send(:remove_const, :EcpayController) if defined?(Webhooks::EcpayController)
    Object.send(:remove_const, :Webhooks) if defined?(Webhooks)
  end

  describe "with --newebpay" do
    let(:newebpay_keys) { {merchant_id: "MS12345678", hash_key: "k" * 32, hash_iv: "i" * 16} }

    def load_initializer(environment, credentials)
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
      allow(Rails.application).to receive(:credentials).and_return(credentials)
      load File.join(@destination, "config/initializers/taiwan_payments.rb")
    end

    it "leaves NewebPay out unless asked" do
      generate

      expect(generated("config/initializers/taiwan_payments.rb")).not_to match(/newebpay/i)
      expect(File).not_to exist(File.join(@destination, "app/controllers/webhooks/newebpay_controller.rb"))
      expect(generated("config/routes.rb")).not_to include("newebpay")
    end

    it "reads NewebPay's keys from Rails credentials in every environment, since it has no public test merchant" do
      generate("--newebpay")

      load_initializer("development", {newebpay: {payments: newebpay_keys}})
      expect(TaiwanPayments.newebpay_payments).to have_attributes(env: :sandbox)
      expect(TaiwanPayments.newebpay_payments.credentials.merchant_id).to eq("MS12345678")
      expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("3002607")

      load_initializer("production", {newebpay: {payments: newebpay_keys}})
      expect(TaiwanPayments.newebpay_payments).to have_attributes(env: :production)
    end

    it "boots without NewebPay keys, and says what is missing when the client is used" do
      generate("--newebpay")

      load_initializer("development", {})

      expect(TaiwanPayments.ecpay_payments).to have_attributes(env: :sandbox)
      expect { TaiwanPayments.newebpay_payments }.to raise_error(TaiwanPayments::ConfigurationError, /newebpay_payments is not configured/)
    end

    it "says in the initializer that the support is experimental" do
      generate("--newebpay")

      expect(generated("config/initializers/taiwan_payments.rb")).to include("NewebPay (藍新) support is experimental", "https://cwww.newebpay.com")
    end

    it "creates a notification controller and routes NewebPay to it, beside ECPay's" do
      generate("--newebpay")

      controller = generated("app/controllers/webhooks/newebpay_controller.rb")
      expect(controller).to include("include TaiwanPayments::Webhooks", "newebpay_payment_notification", "render_newebpay_ack")
      expect { RubyVM::InstructionSequence.compile(controller) }.not_to raise_error
      expect(generated("config/routes.rb")).to include('post "webhooks/newebpay/payment", to: "webhooks/newebpay#payment"',
        'post "webhooks/ecpay/payment", to: "webhooks/ecpay#payment"')
    end

    it "generates a controller that really handles a notification" do
      generate("--newebpay")
      stub_const("ApplicationController", Class.new(ActionController::Base))
      load File.join(@destination, "app/controllers/webhooks/newebpay_controller.rb")
      TaiwanPayments.configure { |config| config.newebpay_payments = newebpay_keys.merge(env: :sandbox) }
      payload = TaiwanPayments::Testing.newebpay_payment_notification(TaiwanPayments.newebpay_payments, order_no: "ORD1", amount: 100)

      status, _headers, body = Webhooks::NewebpayController.action(:payment).call(Rack::MockRequest.env_for("/", method: "POST", params: payload))

      expect(status).to eq(200)
      expect(body.each.to_a.join).to eq("OK")
    ensure
      Webhooks.send(:remove_const, :NewebpayController) if defined?(Webhooks::NewebpayController)
      Object.send(:remove_const, :Webhooks) if defined?(Webhooks)
    end

    it "leaves both controllers out with --skip-webhooks" do
      generate("--newebpay", "--skip-webhooks")

      expect(generated("config/initializers/taiwan_payments.rb")).to include("config.newebpay_payments")
      expect(File).not_to exist(File.join(@destination, "app/controllers/webhooks/newebpay_controller.rb"))
      expect(generated("config/routes.rb")).not_to include("webhooks")
    end

    it "tells the developer how to get NewebPay's keys" do
      expect(generate("--newebpay")).to include("NewebPay support is experimental", "https://cwww.newebpay.com", "/webhooks/newebpay/payment")
    end

    it "says nothing of NewebPay otherwise" do
      expect(generate).not_to include("NewebPay")
    end
  end

  describe "with --ezpay" do
    let(:ezpay_keys) { {merchant_id: "34567890", hash_key: "k" * 32, hash_iv: "i" * 16} }

    def load_initializer(environment, credentials)
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
      allow(Rails.application).to receive(:credentials).and_return(credentials)
      load File.join(@destination, "config/initializers/taiwan_payments.rb")
    end

    it "leaves ezPay out unless asked" do
      expect(generate).not_to match(/ezpay/i)
      expect(generated("config/initializers/taiwan_payments.rb")).not_to match(/ezpay/i)
    end

    it "reads ezPay's keys from Rails credentials in every environment, since it has no public test merchant" do
      generate("--ezpay")

      load_initializer("development", {ezpay: {invoices: ezpay_keys}})
      expect(TaiwanPayments.ezpay_invoices).to be_a(TaiwanPayments::EzPay::InvoiceClient).and have_attributes(env: :sandbox)
      expect(TaiwanPayments.ezpay_invoices.credentials.merchant_id).to eq("34567890")
      expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("3002607")

      load_initializer("production", {ezpay: {invoices: ezpay_keys}})
      expect(TaiwanPayments.ezpay_invoices).to have_attributes(env: :production)
    end

    it "boots without ezPay keys, and says what is missing when the client is used" do
      generate("--ezpay")

      load_initializer("development", {})

      expect(TaiwanPayments.ecpay_invoices).to have_attributes(env: :sandbox)
      expect { TaiwanPayments.ezpay_invoices }.to raise_error(TaiwanPayments::ConfigurationError, /ezpay_invoices is not configured/)
    end

    # An invoice vendor never calls back, so there is nothing to route.
    it "adds no controller or route of its own" do
      generate("--ezpay")

      expect(Dir.children(File.join(@destination, "app/controllers/webhooks"))).to eq(["ecpay_controller.rb"])
      expect(generated("config/routes.rb")).not_to include("ezpay")
    end

    it "says that the support is experimental, and how to get ezPay's keys" do
      expect(generate("--ezpay")).to include("ezPay support is experimental", "https://cinv.ezpay.com.tw", "字軌")
      expect(generated("config/initializers/taiwan_payments.rb")).to include("ezPay (簡單付) e-invoice support is experimental",
        "https://cinv.ezpay.com.tw")
    end

    it "sets up NewebPay and ezPay together" do
      generate("--newebpay", "--ezpay")

      load_initializer("development", {ezpay: {invoices: ezpay_keys}, newebpay: {payments: {merchant_id: "MS12345678", hash_key: "k" * 32, hash_iv: "i" * 16}}})

      expect(TaiwanPayments.newebpay_payments).to have_attributes(env: :sandbox)
      expect(TaiwanPayments.ezpay_invoices).to have_attributes(env: :sandbox)
      expect(generated("config/initializers/taiwan_payments.rb").scan("config.env = :sandbox").size).to eq(1)
    end
  end

  it "can leave the controller and route out" do
    generate("--skip-webhooks")

    expect(File).to exist(File.join(@destination, "config/initializers/taiwan_payments.rb"))
    expect(File).not_to exist(File.join(@destination, "app/controllers/webhooks/ecpay_controller.rb"))
    expect(generated("config/routes.rb")).not_to include("webhooks")
  end

  it "tells the developer what to do next" do
    expect(generate).to include("taiwan_payments is ready", "taiwan_payments_form(@form)", "/webhooks/ecpay/payment")
  end
end
