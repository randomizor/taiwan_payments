# frozen_string_literal: true

module TaiwanPayments
  # 統一編號: the 8-digit number identifying a Taiwanese company or organisation.
  # A buyer supplies one when they need a business (B2B) invoice.
  module TaxId
    FORMAT = /\A\d{8}\z/
    WEIGHTS = [1, 2, 1, 2, 1, 2, 4, 1].freeze

    module_function

    # Checks the Ministry of Finance checksum, so a typo can be caught in a
    # form before the vendor rejects the invoice.
    def valid?(value)
      text = value.to_s
      return false unless FORMAT.match?(text)

      digits = text.chars.map(&:to_i)
      sum = digits.zip(WEIGHTS).sum { |digit, weight| (digit * weight).digits.sum }
      # Since 2023 the sum must be divisible by 5 (previously 10), a change
      # made to enlarge the number space. When the seventh digit is 7 its
      # product is 28, whose digits may count as either 10 or 1.
      (sum % 5).zero? || (digits[6] == 7 && ((sum + 1) % 5).zero?)
    end
  end
end
