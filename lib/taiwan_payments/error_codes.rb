# frozen_string_literal: true

require "yaml"

module TaiwanPayments
  # English and Japanese renderings of vendor status codes. The vendors
  # publish their code lists in Chinese, and ECPay only inside the merchant
  # back office, so each table holds the codes confirmed from public docs or
  # observed in the sandbox. Unknown codes fall back to the vendor's own message.
  module ErrorCodes
    TABLES = Dir[File.join(__dir__, "error_codes", "*.yml")].to_h do |path|
      [File.basename(path, ".yml").to_sym, YAML.safe_load_file(path).freeze]
    end.freeze

    module_function

    # @param locale [Symbol] :en or :ja. Chinese is the vendor's own message.
    # @return [String, nil] our wording for the code, if known
    def translate(table, code, locale = :en)
      TABLES.fetch(table).dig(code.to_s, locale.to_s)
    end
  end
end
