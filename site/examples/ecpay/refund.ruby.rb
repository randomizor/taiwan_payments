require "taiwan_payments"

order_no, trade_no, amount = ARGV
payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant

# Also: capture, cancel_capture and void_authorization, with the same arguments.
result = payments.refund(order_no: order_no, trade_no: trade_no, amount: Integer(amount))
puts "Refunded: #{result.message}"
