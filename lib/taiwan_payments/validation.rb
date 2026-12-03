# frozen_string_literal: true

module TaiwanPayments
  # Shared guards for request builders. Messages name both our keyword and the
  # vendor's field so a developer can find the rule in either set of docs.
  module Validation
    module_function

    def fail!(field, english, chinese, japanese)
      raise ValidationError.new(english, field: field, zh: chinese, ja: japanese)
    end

    def label(field, vendor_field)
      vendor_field ? "#{field} (#{vendor_field})" : field.to_s
    end

    def present!(value, field, vendor_field = nil)
      name = label(field, vendor_field)
      fail!(field, "#{name} is required", "#{name} 為必填", "#{name} は必須です") if value.to_s.strip.empty?
      value
    end

    def max_length!(value, max, field, vendor_field = nil)
      return value if value.to_s.length <= max

      name = label(field, vendor_field)
      fail!(field, "#{name} must be at most #{max} characters (got #{value.to_s.length})",
        "#{name} 長度不可超過 #{max} 個字元（目前 #{value.to_s.length}）",
        "#{name} は #{max} 文字以内で指定してください（現在 #{value.to_s.length} 文字）")
    end

    # Each hint completes the sentence "<name> ..." in its language.
    def format!(value, pattern, field, vendor_field, english_hint, chinese_hint, japanese_hint)
      return value if pattern.match?(value.to_s)

      name = label(field, vendor_field)
      fail!(field, "#{name} #{english_hint} (got #{value.inspect})", "#{name} #{chinese_hint}（收到 #{value.inspect}）",
        "#{name} は#{japanese_hint}（受け取った値: #{value.inspect}）")
    end

    def http_url!(value, field, vendor_field = nil, max: 200)
      format!(value, %r{\Ahttps?://\S+\z}i, field, vendor_field, "must be an http(s) URL", "必須是 http(s) 網址",
        "http(s) の URL である必要があります")
      max_length!(value, max, field, vendor_field)
    end

    def one_of!(value, allowed, field, vendor_field = nil)
      return value if allowed.include?(value)

      name = label(field, vendor_field)
      list = allowed.map(&:inspect).join(", ")
      fail!(field, "#{name} must be one of #{list} (got #{value.inspect})", "#{name} 必須是 #{list} 其中之一（收到 #{value.inspect}）",
        "#{name} は #{list} のいずれかである必要があります（受け取った値: #{value.inspect}）")
    end
  end
end
