# frozen_string_literal: true

module TaiwanPayments
  HostedForm = Data.define(:action_url, :fields, :http_method)

  # ECPay and NewebPay both reject checkouts that do not arrive as a browser
  # form POST (server-side posts and iframes are detected and refused), so the
  # gem never submits a checkout itself. It returns the exact fields and lets
  # the app render them, or renders an auto-submitting form on request.
  class HostedForm
    HTML_ESCAPES = {"&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;", "'" => "&#39;"}.freeze
    private_constant :HTML_ESCAPES

    def initialize(action_url:, fields:, http_method: "post")
      super(
        action_url: action_url.to_s.freeze,
        fields: fields.to_h { |name, value| [name.to_s, value.to_s] }.freeze,
        http_method: http_method.to_s.freeze
      )
    end

    # @param nonce [String, nil] CSP nonce for the inline auto-submit script
    # @param auto_submit [Boolean] false renders a visible submit button instead
    # @return [String] HTML; mark it html_safe yourself outside the Rails helper
    def to_html(auto_submit: true, nonce: nil, id: "taiwan-payments-form", submit_text: "Continue to payment")
      inputs = fields.map { |name, value| %(  <input type="hidden" name="#{h(name)}" value="#{h(value)}">\n) }.join
      button = %(<button type="submit">#{h(submit_text)}</button>)
      open_tag = %(<form id="#{h(id)}" method="#{h(http_method)}" action="#{h(action_url)}" accept-charset="UTF-8">\n)

      return "#{open_tag}#{inputs}  #{button}\n</form>\n" unless auto_submit

      # The script finds the form relative to itself so no value is ever
      # interpolated into JavaScript, and calls the prototype's submit because
      # a field named "submit" would otherwise shadow form.submit().
      nonce_attribute = nonce ? %( nonce="#{h(nonce)}") : ""
      "#{open_tag}#{inputs}  <noscript>#{button}</noscript>\n</form>\n" \
        "<script#{nonce_attribute}>HTMLFormElement.prototype.submit.call(document.currentScript.previousElementSibling);</script>\n"
    end

    private

    def h(value)
      value.to_s.gsub(/[&<>"']/, HTML_ESCAPES)
    end
  end
end
