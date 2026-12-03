# frozen_string_literal: true

module TaiwanPayments
  # View helper, mixed into ActionView by the Railtie.
  module FormHelper
    # Renders a checkout form that sends the customer's browser to the
    # vendor's payment page.
    #
    #   <%= taiwan_payments_form(@form) %>
    #
    # @param hosted_form [HostedForm] from a client's `checkout`
    # @param options see {HostedForm#to_html}; `auto_submit: false` shows a button
    def taiwan_payments_form(hosted_form, **options)
      # Apps with a strict Content-Security-Policy block inline scripts that
      # lack the request's nonce, which would leave the customer on a blank page.
      options[:nonce] ||= content_security_policy_nonce if respond_to?(:content_security_policy_nonce)
      # to_html escapes every value it interpolates.
      hosted_form.to_html(**options).html_safe
    end
  end
end
