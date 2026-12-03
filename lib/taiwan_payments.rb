# frozen_string_literal: true

require "json"
require "openssl"
require "digest"

require_relative "taiwan_payments/version"
require_relative "taiwan_payments/errors"
require_relative "taiwan_payments/validation"
require_relative "taiwan_payments/php_compat"
require_relative "taiwan_payments/hex_aes"
require_relative "taiwan_payments/money"
require_relative "taiwan_payments/decimal"
require_relative "taiwan_payments/taipei_time"
require_relative "taiwan_payments/credentials"
require_relative "taiwan_payments/environment"
require_relative "taiwan_payments/redactor"
require_relative "taiwan_payments/instrumentation"
require_relative "taiwan_payments/http_client"
require_relative "taiwan_payments/hosted_form"
require_relative "taiwan_payments/payment_instructions"
require_relative "taiwan_payments/error_codes"
require_relative "taiwan_payments/tax_id"
require_relative "taiwan_payments/invoice"
require_relative "taiwan_payments/ecpay"
require_relative "taiwan_payments/newebpay"
require_relative "taiwan_payments/ezpay"
require_relative "taiwan_payments/configuration"

# Unit specs load the gem before Rails; spec/taiwan_payments/loading_spec.rb
# covers both sides of this in subprocesses.
# :nocov:
require_relative "taiwan_payments/railtie" if defined?(::Rails::Railtie)
# :nocov:

# Payments and e-invoicing for Taiwan: ECPay (綠界), and experimentally
# NewebPay (藍新) payments and ezPay (簡單付) e-invoices. See README.md for a
# quick start.
module TaiwanPayments
  class << self
    # Language used for Error#message. Vendor messages are Chinese, so English
    # is the default for the audience that cannot read them.
    #
    # @return [Symbol] :en, :zh_tw or :ja
    def locale
      Thread.current[:taiwan_payments_locale] || @locale || :en
    end

    def locale=(value)
      @locale = normalize_locale(value)
    end

    def with_locale(value)
      previous = Thread.current[:taiwan_payments_locale]
      Thread.current[:taiwan_payments_locale] = normalize_locale(value)
      yield
    ensure
      Thread.current[:taiwan_payments_locale] = previous
    end

    private

    # Accepts whatever an app already has to hand ("zh-TW", :"zh-TW", :zh_tw,
    # "ja-JP", I18n.locale) so callers do not need a mapping table of their own.
    def normalize_locale(value)
      text = value.to_s.downcase
      return :zh_tw if text.start_with?("zh")

      text.start_with?("ja") ? :ja : :en
    end
  end
end
