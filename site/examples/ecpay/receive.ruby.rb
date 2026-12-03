require "taiwan_payments"

PAYMENTS = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant

# Call this from the route behind ReturnURL. `fields` is the form-encoded POST
# body as a Hash. Send the return value back as plain text with HTTP 200.
def handle_ecpay_callback(fields)
  notification = PAYMENTS.notification(fields) # raises SignatureError unless ECPay signed it

  if notification.paid?
    # Mark the order paid once, after comparing notification.amount with your own total.
  elsif notification.awaiting_payment?
    # Show notification.payment_instructions to the customer. A paid callback follows.
  elsif notification.failed?
    # notification.status_code and notification.message say why.
  end

  notification.ack # "1|OK"
end
