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
