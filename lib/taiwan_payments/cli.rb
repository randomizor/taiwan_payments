# frozen_string_literal: true

require "optparse"
require "tmpdir"
require_relative "../taiwan_payments"
require_relative "glossary"

module TaiwanPayments
  # The `taiwan_payments` command: small tools for the moments when an
  # integration misbehaves and you need to see what the vendor sees, plus a
  # way to try a vendor's test environment before writing any code.
  class CLI
    USAGE = <<~TEXT
      Usage: taiwan_payments COMMAND [options]

      Look things up
        glossary TERM          Explain a vendor field or a Taiwanese payment term
                               (try: glossary 載具, glossary RelateNumber)
        tax-id NUMBER          Check a company tax ID (統一編號)

      Debug ECPay
        ecpay mac PARAMS       Compute a CheckMacValue, or verify the one in PARAMS.
                               PARAMS is a form body, a JSON object, or - for stdin.
                               --raw takes values as typed instead of URL-decoding them.
        ecpay decrypt DATA     Decrypt the Data of an e-invoice request or response.
                               DATA is the Base64 text, the whole JSON body, or -.

      Try ECPay's test environment
        ecpay checkout         Write a checkout page for a test payment
                               [--amount N] [--order-no NO] [--item NAME] [--method METHOD]
                               [--return-url URL] [--output PATH] [--open]
        ecpay query ORDER_NO   Ask ECPay for the state of an order
        ecpay invoice          Issue a test invoice
                               [--amount N] [--order-no NO] [--item NAME] [--email EMAIL]

      Debug and try NewebPay (experimental; needs your own test merchant)
        newebpay decrypt DATA  Decrypt a TradeInfo, PostData_ or EncryptData value.
                               DATA is the hex text, a whole callback as a form body
                               or JSON object, or - for stdin.
        newebpay sha DATA      Compute a TradeSha, or verify the one in DATA.
        newebpay checkout      Write a checkout page for a test payment
                               [--amount N] [--order-no NO] [--item NAME]
                               [--notify-url URL] [--output PATH] [--open]
        newebpay query ORDER_NO --amount N
                               Ask NewebPay for the state of an order

      Debug and try ezPay (experimental; needs your own test merchant)
        ezpay decrypt DATA     Decrypt a PostData_, or the Result of a mobile barcode
                               or donation code check. DATA is the hex text, a whole
                               request as a form body, a response as JSON, or -.
        ezpay invoice          Issue a test invoice
                               [--amount N] [--order-no NO] [--item NAME] [--email EMAIL]
        ezpay find ORDER_NO --amount N
                               Look an invoice up by its order number and total

      Common options
            --zh               Show messages in Chinese where available
            --ja               Show messages in Japanese where available
            --production       Use the production environment (needs your own keys)
        -h, --help             Show this help
        -v, --version          Show the version

      Keys come from the environment. ECPay's default to its public test merchants;
      NewebPay and ezPay have none, so their keys are always required:
        ECPay payments   ECPAY_MERCHANT_ID  ECPAY_HASH_KEY  ECPAY_HASH_IV
        ECPay invoices   ECPAY_INVOICE_MERCHANT_ID  ECPAY_INVOICE_HASH_KEY  ECPAY_INVOICE_HASH_IV
        NewebPay         NEWEBPAY_MERCHANT_ID  NEWEBPAY_HASH_KEY  NEWEBPAY_HASH_IV
        ezPay            EZPAY_MERCHANT_ID  EZPAY_HASH_KEY  EZPAY_HASH_IV
    TEXT

    # Published by ECPay for its stage environment.
    TEST_CARD = "4311-9522-2222-2222, any future expiry, security code 222, SMS code 1234"
    # From the test script in NewebPay's manual.
    NEWEBPAY_TEST_CARD = "4000-2211-1111-1111, any future expiry, any security code"
    NEWEBPAY_ENCRYPTED_FIELDS = %w[TradeInfo PostData_ EncryptData_ EncryptData].freeze
    # A request's PostData_, and the Result of the two checks. The Result
    # of every other answer is plain JSON.
    EZPAY_ENCRYPTED_FIELDS = %w[PostData_ Result].freeze
    OPENERS = {/darwin/ => %w[open], /linux|bsd/ => %w[xdg-open], /mswin|mingw|cygwin/ => ["cmd", "/c", "start", ""]}.freeze

    class UsageError < StandardError; end

    # @param opener [#call] receives a file path to show in a browser
    def initialize(argv, out: $stdout, err: $stderr, stdin: $stdin, env: ENV, opener: nil)
      @argv = argv.dup
      @out = out
      @err = err
      @stdin = stdin
      @env = env
      @opener = opener || method(:open_in_browser)
      @production = false
    end

    # @return [Integer] process exit status
    def run
      previous_locale = TaiwanPayments.locale
      extract_global_options!
      dispatch(@argv.shift)
    rescue UsageError, OptionParser::ParseError => error
      @err.puts "#{error.message}\n\n#{USAGE}"
      2
    rescue TaiwanPayments::Error => error
      @err.puts "Error: #{error.message}"
      1
    ensure
      TaiwanPayments.locale = previous_locale
    end

    private

    def extract_global_options!
      TaiwanPayments.locale = :zh_tw if @argv.delete("--zh")
      TaiwanPayments.locale = :ja if @argv.delete("--ja")
      @production = !@argv.delete("--production").nil?
    end

    def dispatch(command)
      case command
      when nil, "help", "-h", "--help" then say(USAGE)
      when "version", "-v", "--version" then say(VERSION)
      when "glossary" then glossary
      when "tax-id" then tax_id
      when "ecpay" then ecpay(@argv.shift)
      when "newebpay" then newebpay(@argv.shift)
      when "ezpay" then ezpay(@argv.shift)
      else raise UsageError, "unknown command: #{command}"
      end
    end

    def ecpay(command)
      case command
      when "mac" then ecpay_mac
      when "decrypt" then ecpay_decrypt
      when "checkout" then ecpay_checkout
      when "query" then ecpay_query
      when "invoice" then issue_test_invoice(invoice_client)
      else raise UsageError, "unknown ecpay command: #{command.inspect}"
      end
    end

    def newebpay(command)
      case command
      when "decrypt" then newebpay_decrypt
      when "sha" then newebpay_sha
      when "checkout" then newebpay_checkout
      when "query" then newebpay_query
      else raise UsageError, "unknown newebpay command: #{command.inspect}"
      end
    end

    def ezpay(command)
      case command
      when "decrypt" then ezpay_decrypt
      when "invoice" then issue_test_invoice(ezpay_client)
      when "find" then ezpay_find
      else raise UsageError, "unknown ezpay command: #{command.inspect}"
      end
    end

    def say(text)
      @out.puts text
      0
    end

    def argument!(name)
      @argv.shift || raise(UsageError, "missing #{name}")
    end

    # "-" reads standard input, so secrets and long payloads can be piped in
    # and stay out of shell history.
    def text_argument!(name)
      value = argument!(name)
      (value == "-") ? @stdin.read.to_s.strip : value
    end

    def glossary
      query = argument!("TERM")
      matches = Glossary.search(query)
      return fail_with("No glossary entry matches #{query.inspect}.") if matches.empty?

      locale = TaiwanPayments.locale
      matches.each do |entry|
        @out.puts "#{entry.term}  #{entry.zh}  [#{Glossary::TABLES.fetch(entry.table).heading(locale)}]"
        @out.puts "  #{entry.meaning(locale)}"
        @out.puts "  #{(locale == :ja) ? "この gem では" : "In this gem"}: #{entry.gem.delete("`")}"
        @out.puts
      end
      0
    end

    def tax_id
      number = argument!("NUMBER")
      return say("#{number} is a valid tax ID (統一編號).") if TaxId.valid?(number)

      fail_with("#{number} is not a valid tax ID (統一編號): it must be 8 digits with a correct checksum.")
    end

    def ecpay_mac
      raw = false
      OptionParser.new { |options| options.on("--raw") { raw = true } }.parse!(@argv)
      text = text_argument!("PARAMS")
      client = payment_client
      # ECPay signs a query response as one piece of text. A value in it may
      # contain "&", so it is checked whole before being split into fields.
      keys = {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}
      return say("CheckMacValue is valid.") if raw && ECPay::CheckMacValue.valid_body?(text, **keys)

      params = parse_params(text, raw)
      given = params.delete(ECPay::CheckMacValue::FIELD)
      expected = client.check_mac_value(params)
      return say(expected) if given.nil?
      return say("CheckMacValue is valid.") if expected.casecmp?(given)

      fail_with("CheckMacValue does NOT match.\n  given:    #{given}\n  expected: #{expected}\n" \
        "Check the keys, and try --raw if the values were copied already decoded.")
    end

    # Form bodies arrive URL-encoded, while values copied from a log or a
    # query response are usually already decoded; --raw keeps them as typed.
    def parse_params(text, raw)
      return json_object(text, "PARAMS").transform_values(&:to_s) if text.start_with?("{")

      raw ? ECPay::ResponseBody.parse(text) : PhpCompat.parse_query(text)
    end

    def ecpay_decrypt
      text = text_argument!("DATA")
      data = text.start_with?("{") ? json_object(text, "DATA")["Data"] : text
      credentials = invoice_client.credentials
      say(JSON.pretty_generate(ECPay::AesCipher.decrypt(data, hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)))
    end

    def json_object(text, name)
      JSON.parse(text)
    rescue JSON::ParserError
      raise UsageError, "#{name} looks like JSON but could not be parsed"
    end

    def ecpay_checkout
      options = {amount: 100, order_no: "TWP#{Time.now.to_i}", item: "Test item", method: "all",
                 return_url: "https://example.com/webhooks/ecpay", output: nil, open: false}
      OptionParser.new do |parser|
        parser.on("--amount N", Integer) { |value| options[:amount] = value }
        parser.on("--order-no NO") { |value| options[:order_no] = value }
        parser.on("--item NAME") { |value| options[:item] = value }
        parser.on("--method METHOD") { |value| options[:method] = value }
        parser.on("--return-url URL") { |value| options[:return_url] = value }
        parser.on("--output PATH") { |value| options[:output] = value }
        parser.on("--open") { options[:open] = true }
      end.parse!(@argv)

      form = payment_client.checkout(order_no: options[:order_no], amount: options[:amount], description: options[:item],
        items: [options[:item]], return_url: options[:return_url], payment_method: options[:method].to_sym)
      path = options[:output] || File.join(Dir.tmpdir, "taiwan_payments_checkout_#{options[:order_no]}.html")
      File.write(path, "<!doctype html>\n<meta charset=\"utf-8\">\n<title>ECPay checkout #{options[:order_no]}</title>\n#{form.to_html}")

      @out.puts "Order #{options[:order_no]} for NT$#{options[:amount]}: checkout page written to #{path}"
      @out.puts "Test card: #{TEST_CARD}" unless @production
      @out.puts "Afterwards: taiwan_payments ecpay query #{options[:order_no]}"
      @opener.call(path) if options[:open]
      0
    end

    def ecpay_query
      order_no = argument!("ORDER_NO")
      trade = payment_client.query(order_no: order_no)
      return fail_with("ECPay has no trade for #{order_no}. The customer may never have reached the payment page.") if trade.nil?

      say("#{trade.order_no}: #{trade.status} (TradeStatus #{trade.status_code}), NT$#{trade.amount}, " \
        "ECPay trade no #{trade.trade_no}, paid at #{trade.paid_at || "-"}")
    end

    # @param client [ECPay::InvoiceClient, EzPay::InvoiceClient]
    def issue_test_invoice(client)
      options = {amount: 100, order_no: "TWP#{Time.now.to_i}", email: "test@example.com", item: "Test item"}
      OptionParser.new do |parser|
        parser.on("--amount N", Integer) { |value| options[:amount] = value }
        parser.on("--order-no NO") { |value| options[:order_no] = value }
        parser.on("--email EMAIL") { |value| options[:email] = value }
        parser.on("--item NAME") { |value| options[:item] = value }
      end.parse!(@argv)

      invoice = Invoice.new(order_no: options[:order_no], buyer: {email: options[:email]},
        items: [{name: options[:item], unit_price: options[:amount]}])
      result = client.issue(invoice)
      say("Issued invoice #{result.invoice_no} (random number #{result.random_number}) for NT$#{invoice.total}, " \
        "order #{options[:order_no]}, at #{result.issued_at}")
    end

    # The value is usually copied out of a log together with the callback
    # around it, so the whole callback is accepted and the hex picked out.
    def newebpay_fields(text)
      return json_object(text, "DATA").transform_values(&:to_s) if text.start_with?("{")

      text.include?("=") ? PhpCompat.parse_query(text) : {"TradeInfo" => text}
    end

    def newebpay_decrypt
      fields = newebpay_fields(text_argument!("DATA"))
      data = fields.values_at(*NEWEBPAY_ENCRYPTED_FIELDS).compact.first
      raise UsageError, "DATA has none of #{NEWEBPAY_ENCRYPTED_FIELDS.join(", ")} to decrypt" if data.nil?

      plaintext = newebpay_client.decrypt(data)
      parsed = NewebPay::ResponseBody.parse(plaintext)
      say(parsed.empty? ? plaintext : JSON.pretty_generate(parsed))
    end

    def newebpay_sha
      fields = newebpay_fields(text_argument!("DATA"))
      trade_info = fields["TradeInfo"] || raise(UsageError, "DATA has no TradeInfo")
      expected = newebpay_client.trade_sha(trade_info)
      given = fields["TradeSha"]
      return say(expected) if given.nil?
      return say("TradeSha is valid.") if expected.casecmp?(given)

      fail_with("TradeSha does NOT match.\n  given:    #{given}\n  expected: #{expected}\n" \
        "Check that the keys belong to this merchant and this environment.")
    end

    def newebpay_checkout
      options = {amount: 100, order_no: "TWP#{Time.now.to_i}", item: "Test item", notify_url: nil, output: nil, open: false}
      OptionParser.new do |parser|
        parser.on("--amount N", Integer) { |value| options[:amount] = value }
        parser.on("--order-no NO") { |value| options[:order_no] = value }
        parser.on("--item NAME") { |value| options[:item] = value }
        parser.on("--notify-url URL") { |value| options[:notify_url] = value }
        parser.on("--output PATH") { |value| options[:output] = value }
        parser.on("--open") { options[:open] = true }
      end.parse!(@argv)

      form = newebpay_client.checkout(order_no: options[:order_no], amount: options[:amount], description: options[:item],
        notify_url: options[:notify_url])
      path = options[:output] || File.join(Dir.tmpdir, "taiwan_payments_checkout_#{options[:order_no]}.html")
      File.write(path, "<!doctype html>\n<meta charset=\"utf-8\">\n<title>NewebPay checkout #{options[:order_no]}</title>\n#{form.to_html}")

      @out.puts "Order #{options[:order_no]} for NT$#{options[:amount]}: checkout page written to #{path}"
      @out.puts "Test card: #{NEWEBPAY_TEST_CARD}" unless @production
      @out.puts "Afterwards: taiwan_payments newebpay query #{options[:order_no]} --amount #{options[:amount]}"
      @opener.call(path) if options[:open]
      0
    end

    def newebpay_query
      amount = nil
      OptionParser.new { |parser| parser.on("--amount N", Integer) { |value| amount = value } }.parse!(@argv)
      order_no = argument!("ORDER_NO")
      raise UsageError, "newebpay query needs --amount N: NewebPay signs a query with the order's amount" if amount.nil?

      trade = newebpay_client.query(order_no: order_no, amount: amount)
      if trade.nil?
        return fail_with("NewebPay has no trade for #{order_no}. The customer may never have reached the payment page.\n" \
          "Do not retry in a loop: after too many misses NewebPay locks queries for four hours.")
      end

      say("#{trade.order_no}: #{trade.status} (TradeStatus #{trade.status_code}), NT$#{trade.amount}, " \
        "NewebPay trade no #{trade.trade_no}, paid at #{trade.paid_at || "-"}")
    end

    def ezpay_decrypt
      text = text_argument!("DATA")
      fields =
        if text.start_with?("{") then json_object(text, "DATA")
        elsif text.include?("=") then PhpCompat.parse_query(text)
        else {"PostData_" => text}
        end
      data = fields.values_at(*EZPAY_ENCRYPTED_FIELDS).find { |value| HexAes::HEX.match?(value.to_s) }
      # Every other answer carries its Result as readable JSON.
      raise UsageError, "DATA has no PostData_ or encrypted Result to decrypt" if data.nil?

      credentials = ezpay_client.credentials
      plaintext = EzPay::AesCipher.decrypt(data, hash_key: credentials.hash_key, hash_iv: credentials.hash_iv)
      say(JSON.pretty_generate(PhpCompat.parse_query(plaintext)))
    end

    def ezpay_find
      amount = nil
      OptionParser.new { |parser| parser.on("--amount N", Integer) { |value| amount = value } }.parse!(@argv)
      order_no = argument!("ORDER_NO")
      raise UsageError, "ezpay find needs --amount N: ezPay looks an invoice up by its order number and total together" if amount.nil?

      record = ezpay_client.find(order_no: order_no, amount: amount)
      return fail_with("ezPay has no invoice for order #{order_no} with a total of NT$#{amount}.") if record.nil?

      say("#{record.order_no}: invoice #{record.invoice_no} (random number #{record.random_number}), NT$#{record.total}, " \
        "issued at #{record.issued_at}, #{record.voided? ? "voided" : "not voided"}, " \
        "#{record.uploaded? ? "uploaded" : "not yet uploaded"} to the Ministry of Finance")
    end

    def fail_with(message)
      @err.puts message
      1
    end

    def payment_client
      build_client(ECPay::PaymentClient, "ECPAY")
    end

    def invoice_client
      build_client(ECPay::InvoiceClient, "ECPAY_INVOICE")
    end

    def newebpay_client
      build_client(NewebPay::PaymentClient, "NEWEBPAY")
    end

    def ezpay_client
      build_client(EzPay::InvoiceClient, "EZPAY")
    end

    def build_client(client_class, prefix)
      keys = {merchant_id: @env["#{prefix}_MERCHANT_ID"], hash_key: @env["#{prefix}_HASH_KEY"], hash_iv: @env["#{prefix}_HASH_IV"]}
      return client_class.new(**keys, env: @production ? :production : :sandbox) if keys.values.any?
      return client_class.sandbox if !@production && client_class.respond_to?(:sandbox)

      # The public test keys are useless against production, and silently
      # falling back to them would look like a signature bug. NewebPay and
      # ezPay have no public test keys at all.
      needed = @production ? "--production needs" : "this command needs"
      raise ConfigurationError.new("#{needed} #{prefix}_MERCHANT_ID, #{prefix}_HASH_KEY and #{prefix}_HASH_IV in the environment",
        zh: "必須設定環境變數 #{prefix}_MERCHANT_ID、#{prefix}_HASH_KEY、#{prefix}_HASH_IV",
        ja: "環境変数 #{prefix}_MERCHANT_ID、#{prefix}_HASH_KEY、#{prefix}_HASH_IV の設定が必要です")
    end

    def open_in_browser(path)
      command = OPENERS.find { |platform, _| platform.match?(RUBY_PLATFORM) }&.last
      return if command && system(*command, path)

      @err.puts "Could not open a browser. Open this file yourself: #{path}"
    end
  end
end
