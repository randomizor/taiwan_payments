# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Reads what NewebPay answers with, whether an API response or a decrypted
    # TradeInfo. The request's RespondType decides the shape: "JSON" nests the
    # details under `Result`, "String" sends one flat query string.
    module ResponseBody
      module_function

      # Both shapes come out the same: `Status` and `Message` followed by the
      # fields of `Result`, with every plain value as a String. The two
      # formats disagree on types (JSON sends `"Amt":30` in one response and
      # `"Amt":"30"` in the next), so callers would otherwise handle both.
      #
      # @return [Hash{String => String}] empty when the text is neither shape
      def parse(text)
        text = text.to_s.strip
        fields = text.start_with?("{") ? flatten(JSON.parse(text)) : PhpCompat.parse_query(text)
        fields.transform_values { |value| structured?(value) ? value : value.to_s }
      rescue JSON::ParserError
        {}
      end

      def flatten(data)
        result = data["Result"]
        # ezPay, built on the same platform, sends Result as a JSON string
        # inside the JSON. NewebPay's manual shows an object, and accepting
        # both costs one line.
        result = JSON.parse(result) if result.is_a?(String) && result.start_with?("{")
        data.except("Result").merge(result.is_a?(Hash) ? result : {})
      end
      private_class_method :flatten

      def structured?(value)
        value.is_a?(Hash) || value.is_a?(Array)
      end
      private_class_method :structured?
    end
  end
end
