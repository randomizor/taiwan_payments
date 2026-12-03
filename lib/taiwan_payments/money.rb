# frozen_string_literal: true

module TaiwanPayments
  # TWD has no minor unit and every vendor API takes whole dollars, so a
  # fractional amount is a caller bug rather than something to round away.
  module Money
    module_function

    def twd!(value, field, vendor_field = nil)
      amount = whole_number(value)
      name = Validation.label(field, vendor_field)
      if amount.nil?
        Validation.fail!(field, "#{name} must be a whole number of TWD (got #{value.inspect})",
          "#{name} 必須是新台幣整數金額（收到 #{value.inspect}）",
          "#{name} は新台湾ドル（TWD）の整数である必要があります（受け取った値: #{value.inspect}）")
      end
      unless amount.positive?
        Validation.fail!(field, "#{name} must be greater than 0 (got #{amount})", "#{name} 必須大於 0（收到 #{amount}）",
          "#{name} は 0 より大きい必要があります（受け取った値: #{amount}）")
      end
      amount
    end

    def whole_number(value)
      case value
      when Integer then value
      when String then Integer(value, 10, exception: false)
      when Numeric then (value.finite? && value == value.to_i) ? value.to_i : nil
      end
    end
  end
end
