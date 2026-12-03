# frozen_string_literal: true

module TaiwanPayments
  # Applied to every payload handed to instrumentation subscribers, because
  # those payloads end up in application logs and error trackers. Covers keys
  # and customer PII; matching ignores case since vendor fields are PascalCase.
  module Redactor
    SENSITIVE_KEYS = %w[
      hash_key hashkey hash_iv hashiv checkmacvalue checkvalue
      customername customeraddr customerphone customeremail notifymail notifyphone carriernum
      email phone
    ].freeze
    MASK = "[REDACTED]"

    module_function

    def call(value)
      case value
      when Hash then value.to_h { |key, inner| [key, sensitive?(key) ? MASK : call(inner)] }
      when Array then value.map { |inner| call(inner) }
      else value
      end
    end

    def sensitive?(key)
      SENSITIVE_KEYS.include?(key.to_s.downcase)
    end
  end
end
