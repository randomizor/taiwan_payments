# frozen_string_literal: true

module TaiwanPayments
  # Exact decimal arithmetic for invoice lines. Binary floats would turn
  # 34.9 x 3 into 104.69999999999999, and the vendors reject an invoice whose
  # lines do not add up to its total.
  module Decimal
    # The most the e-invoice format (MIG) allows for a quantity or a unit price.
    PLACES = 7

    module_function

    # @return [Rational] the value as the decimal number it was written as
    def parse(value, field)
      rational =
        case value
        when Integer, Rational then value.to_r
        when Float then (Rational(value.to_s) if value.finite?)
        when String then Rational(value, exception: false)
        when Numeric then (value.to_r if value.finite?)
        end
      return rational if rational

      Validation.fail!(field, "#{field} must be a number (got #{value.inspect})", "#{field} 必須是數字（收到 #{value.inspect}）",
        "#{field} は数値である必要があります（受け取った値: #{value.inspect}）")
    end

    # @return [Integer, Float] a JSON-friendly number; the vendors accept at
    #   most seven decimal places
    def to_number(rational)
      (rational.denominator == 1) ? rational.numerator : rational.round(PLACES).to_f
    end

    # @return [String] the number written out in full, with at most seven
    #   decimal places, for vendors that take numbers as text. Float#to_s
    #   would switch to an exponent for small values.
    def plain(rational)
      scaled = (rational * (10**PLACES)).round(half: :up)
      whole, fraction = scaled.abs.divmod(10**PLACES)
      digits = fraction.zero? ? "" : ".#{fraction.to_s.rjust(PLACES, "0").sub(/0+\z/, "")}"
      "#{"-" if scaled.negative?}#{whole}#{digits}"
    end

    # Taiwan invoices round half up (四捨五入), not to even.
    def round(rational)
      rational.round(half: :up)
    end
  end
end
