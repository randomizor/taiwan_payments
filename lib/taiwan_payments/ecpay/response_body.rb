# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Parser for the `k=v&k=v` bodies ECPay's payment APIs answer with.
    module ResponseBody
      FIELD_START = /\A[A-Za-z][A-Za-z0-9_]*=/

      module_function

      # ECPay does not URL-encode these bodies, so an "&" inside a value
      # ("ItemName=Salt & Pepper") is indistinguishable from a separator. A
      # segment therefore only starts a new field when it looks like `Name=`;
      # anything else is glued back onto the previous value. Decoding is also
      # skipped on purpose: it would turn a literal "+" into a space.
      #
      # @return [Hash{String => String}]
      def parse(body)
        body.to_s.strip.split("&").each_with_object({}) do |segment, fields|
          if FIELD_START.match?(segment) || fields.empty?
            name, value = segment.split("=", 2)
            fields[name] = value.to_s
          else
            fields[fields.keys.last] += "&#{segment}"
          end
        end
      end
    end
  end
end
