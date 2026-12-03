# frozen_string_literal: true

module TaiwanPayments
  Credentials = Data.define(:merchant_id, :hash_key, :hash_iv) do
    def initialize(merchant_id:, hash_key:, hash_iv:)
      super(
        merchant_id: Credentials.required(merchant_id, "merchant_id"),
        hash_key: Credentials.required(hash_key, "hash_key"),
        hash_iv: Credentials.required(hash_iv, "hash_iv")
      )
    end

    # Keys must never reach logs or error trackers, and #inspect is how
    # objects end up in both.
    def inspect
      "#<TaiwanPayments::Credentials merchant_id=#{merchant_id.inspect} hash_key=[REDACTED] hash_iv=[REDACTED]>"
    end
    alias_method :to_s, :inspect

    def self.required(value, name)
      string = value.to_s.strip
      raise ConfigurationError.new("#{name} is required", zh: "#{name} 為必填", ja: "#{name} は必須です") if string.empty?

      string.freeze
    end
  end
end
