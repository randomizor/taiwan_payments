# frozen_string_literal: true

require "simplecov"
SimpleCov.start do
  enable_coverage :branch
  add_filter "/spec/"
  add_filter "/vendor/"
end

require "taiwan_payments"
require "taiwan_payments/testing"
require "webmock/rspec"

Dir[File.join(__dir__, "support", "**", "*.rb")].sort.each { |file| require file }

RSpec.configure do |config|
  config.expect_with(:rspec) { |expectations| expectations.syntax = :expect }
  config.mock_with(:rspec) { |mocks| mocks.verify_partial_doubles = true }
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.include FixtureHelpers

  # Sandbox specs talk to the vendors' real test environments, so they only
  # run when asked for: TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox
  config.filter_run_excluding :sandbox unless ENV["TAIWAN_PAYMENTS_SANDBOX"]
  config.around(:each, :sandbox) do |example|
    WebMock.allow_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!
  end

  config.after { TaiwanPayments.locale = :en }
end
