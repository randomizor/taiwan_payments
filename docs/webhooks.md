# Webhooks

ECPay tells you about a payment by calling URLs you pass at checkout. Getting this part right is what separates a shop that works from one that loses orders.

Most of this page is about ECPay. [NewebPay](#newebpay) works along the same lines, with differences that matter, and has its own section.

## The four URLs

| Argument | ECPay field | Who calls it | What for |
| --- | --- | --- | --- |
| `return_url:` | `ReturnURL` | ECPay's server | The payment result. **This is the one that matters.** |
| `payment_info_url:` | `PaymentInfoURL` | ECPay's server | The ATM account or convenience store code that was issued |
| `order_result_url:` | `OrderResultURL` | The customer's browser, by form POST | The payment result again, to show a "thank you" page |
| `client_back_url:` | `ClientBackURL` | The customer's browser, by a link | Nothing. It is just a "back to shop" button. |

Mark orders paid from `return_url` only. The browser may never come back, and a link carries no proof of payment.

All of them must be reachable from the public internet on port 80 or 443. In development, run a tunnel such as ngrok or cloudflared and pass its URL.

## Receiving a callback

With Rails:

```ruby
module Webhooks
  class EcpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = ecpay_payment_notification
      order = Order.find_by!(number: notification.order_no)

      if notification.paid? && !order.paid?
        raise "amount mismatch" unless notification.amount == order.total

        order.mark_paid!(trade_no: notification.trade_no, paid_at: notification.paid_at)
      elsif notification.awaiting_payment?
        order.update!(payment_instructions: notification.payment_instructions.to_h)
      elsif notification.failed?
        order.payment_failed!(notification.message)
      end

      render_ecpay_ack
    end
  end
end
```

Without Rails:

```ruby
notification = payments.notification(form_fields) # the POST body as a Hash
# ... update the order ...
[200, {"content-type" => "text/plain"}, [notification.ack]]
```

## Rules that keep orders safe

**Verify first.** `ecpay_payment_notification` and `client.notification` raise `SignatureError` unless ECPay signed the payload with your keys. The Rails concern turns that into HTTP 400 and logs a warning. Never build your own shortcut around this.

**Answer `1|OK`.** ECPay treats anything else, including an HTML error page or a redirect, as a failed delivery and sends the callback again later. Answer `1|OK` once you have recorded the result, including for failed payments and for callbacks you have already processed.

**Be idempotent.** The same callback can arrive more than once. Check the order's state before changing it, as in the example.

**Use `paid?`, not `RtnCode`.** ECPay's back office has a "simulate payment" (模擬付款) button, in production too. It sends `RtnCode=1` with `SimulatePaid=1` and moves no money. `paid?` is false for those. `simulated?` is true.

**Check the amount.** Compare `notification.amount` with what you expected for that order.

**Use the POST body only.** `request.request_parameters` is what ECPay signed. `params` in Rails also contains route and query-string values. The concern uses the right one, and `client.notification` also drops Rails' `controller` and `action` keys if you pass `params` anyway.

**Do slow work later.** ECPay waits only a short time for your answer. Record the result, enqueue a job for emails and fulfilment, and respond.

## Payments that are not instant

For ATM, convenience store code and barcode payments, two callbacks arrive:

1. At `payment_info_url`, right away: `awaiting_payment?` is true and `payment_instructions` tells the customer how to pay.
2. At `return_url`, when the customer has paid: `paid?` is true.

If the customer never pays, no second callback is sent. Expire the order yourself after `payment_instructions.expires_at`.

## Showing a result page with `order_result_url`

After paying, ECPay can POST the result to your site through the customer's browser. Two details bite here.

First, it is a cross-site POST. Browsers do not send `SameSite=Lax` cookies, which is the Rails default for the session cookie, with a POST that comes from another site. Your customer will look logged out on that one request, and Rails' CSRF check would reject it.

Second, `order_result_url` must not be the same URL as `return_url`. Both receive the same fields, so one endpoint would process the order twice and show the customer the text `1|OK`. The gem refuses a checkout where they match.

Handle it in the webhook controller, which needs no session, and redirect to a normal page. The redirect is a top-level GET, so cookies are sent again:

```ruby
# POST /webhooks/ecpay/result
def result
  notification = ecpay_payment_notification
  redirect_to order_path(notification.order_no), status: :see_other
end
```

Treat this request as a way to pick the page to show. Leave marking the order paid to `return_url`.

## When a callback never arrives

Networks fail, deploys happen, and tunnels close. For any order still waiting after a reasonable time, ask ECPay directly:

```ruby
trade = payments.query(order_no: order.number)
order.mark_paid!(trade_no: trade.trade_no) if trade&.paid? && !order.paid?
```

Run this from a scheduled job for orders older than about ten minutes, and spread the calls out. ECPay rate-limits merchants that query too often.

## NewebPay

> **NewebPay support is experimental.** Built from the official spec and tested offline, but not yet verified against NewebPay's sandbox. If you have test credentials, we'd love your help.

NewebPay has three URLs where ECPay has four:

| Argument | NewebPay field | Who calls it | What for |
| --- | --- | --- | --- |
| `notify_url:` | `NotifyURL` | NewebPay's server | The payment result. **This is the one that matters.** |
| `return_url:` | `ReturnURL` | The customer's browser, by form POST | The payment result again, to show a "thank you" page |
| `customer_url:` | `CustomerURL` | The customer's browser, by form POST | The ATM account, store code or barcode that was issued |

```ruby
module Webhooks
  class NewebpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = newebpay_payment_notification
      order = Order.find_by!(number: notification.order_no)

      if notification.paid? && !order.paid?
        raise "amount mismatch" unless notification.amount == order.total

        order.mark_paid!(trade_no: notification.trade_no, paid_at: notification.paid_at)
      elsif notification.failed? && !order.paid?
        order.payment_failed!(notification.message)
      end

      render_newebpay_ack
    end
  end
end
```

Without Rails, `payments.notification(form_fields)` does the same and any 200 response will do.

The rules above hold, with these differences:

**Verification is two steps.** `newebpay_payment_notification` checks `TradeSha` and then decrypts `TradeInfo`. Either can fail, as `SignatureError` or `DecryptionError`, and the Rails concern answers both with HTTP 400.

**Answer with HTTP 200, whatever the body.** NewebPay looks only at the status. A redirect counts as a failure.

**You get about three retries, seconds apart, and then nothing.** ECPay keeps trying for a long time. NewebPay does not: after the third failure it emails the merchant and stops. A deploy at the wrong moment loses the notification for good, so the [reconciliation job](#when-a-callback-never-arrives) is not optional here:

```ruby
trade = payments.query(order_no: order.number, amount: order.total)
order.mark_paid!(trade_no: trade.trade_no) if trade&.paid? && !order.paid?
```

Only query orders whose customer was sent to the payment page. NewebPay locks a merchant out of queries for four hours after too many lookups of order numbers it has never seen.

**Use `paid?`, not `Status`.** `Status=SUCCESS` also arrives when a payment code was issued and when a buy-now-pay-later payment is still under review. `paid?` checks for the payment time as well.

**There is no simulated-payment flag.** NewebPay's test back office can mark an order paid, and only the wording of `message` shows it. That button exists in the test environment only, so `simulated?` is always false.

**Payment codes come through the browser.** The ATM account or store code is POSTed to `customer_url` by the customer's browser, not to your server by NewebPay. It can be replayed, so never let it move a paid order back to waiting. If you set `customer_url`, NewebPay stops showing the code on its own page and yours must show it.

**`return_url` must differ from `notify_url`.** Both receive the same payload. The gem refuses a checkout where they match. Like ECPay's `order_result_url`, it is a cross-site POST without your session cookie: read the order from the payload and redirect.

[NewebPay payments](newebpay-payments.md#callbacks) has the readers and the details.

## Testing callbacks

`TaiwanPayments::Testing` builds payloads that are signed exactly as ECPay signs them, and signed and encrypted as NewebPay does, so your controller specs need no network. See [Testing](testing.md).
