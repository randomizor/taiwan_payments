# frozen_string_literal: true

module TaiwanPayments
  # Optional process-wide setup, for apps with one merchant per product:
  #
  #   TaiwanPayments.configure do |config|
  #     config.env = :production
  #     config.ecpay_payments = {merchant_id: "...", hash_key: "...", hash_iv: "..."}
  #     config.ecpay_invoices = :sandbox # ECPay's public test merchant
  #     config.newebpay_payments = {merchant_id: "MS...", hash_key: "...", hash_iv: "..."}
  #     config.ezpay_invoices = {merchant_id: "3...", hash_key: "...", hash_iv: "..."}
  #   end
  #   TaiwanPayments.ecpay_payments.checkout(...)
  #
  # Nothing in the gem reads this implicitly. Apps with several merchants
  # build their own clients and never need it.
  class Configuration
    CLIENTS = {
      ecpay_payments: ECPay::PaymentClient, ecpay_invoices: ECPay::InvoiceClient, newebpay_payments: NewebPay::PaymentClient,
      ezpay_invoices: EzPay::InvoiceClient
    }.freeze

    # @return [Symbol, String, nil] :sandbox or :production, for every client
    #   that does not name its own
    attr_accessor :env
    # @return [Hash, Symbol, nil] credentials (merchant_id, hash_key, hash_iv
    #   and optionally env or platform_id), or :sandbox for the vendor's
    #   public test merchant, which only ECPay has
    attr_accessor(*CLIENTS.keys)

    # Clients are built on first use, not when configured, so that an app
    # can boot (asset precompilation, CI) where the credentials are absent.
    def build(name)
      client_class = CLIENTS.fetch(name)
      settings = public_send(name)
      return public_sandbox(name, client_class) if settings.to_s == "sandbox"

      settings = settings.to_h.transform_keys(&:to_sym)
      if settings.empty?
        raise ConfigurationError.new("TaiwanPayments.#{name} is not configured; set config.#{name} inside TaiwanPayments.configure",
          zh: "TaiwanPayments.#{name} 尚未設定，請在 TaiwanPayments.configure 中設定 config.#{name}",
          ja: "TaiwanPayments.#{name} が設定されていません。TaiwanPayments.configure の中で config.#{name} を設定してください")
      end

      client_class.new(env: env, **settings)
    end

    private

    def public_sandbox(name, client_class)
      return client_class.sandbox if client_class.respond_to?(:sandbox)

      raise ConfigurationError.new("config.#{name} = :sandbox is not available: this vendor has no public test merchant; " \
        "register a test merchant and set its merchant_id, hash_key and hash_iv",
        zh: "無法使用 config.#{name} = :sandbox：此金流公司沒有公開的測試商店，請自行註冊測試商店並設定 merchant_id、hash_key、hash_iv",
        ja: "config.#{name} = :sandbox は使用できません。この決済プロバイダーには公開のテスト加盟店がありません。" \
          "テスト加盟店を登録し、その merchant_id、hash_key、hash_iv を設定してください")
    end
  end

  @configuration = Configuration.new
  @clients = {}
  @configuration_mutex = Mutex.new

  class << self
    # Yields the configuration for changes. Calling it again adjusts the
    # existing settings and discards clients built from the old ones.
    #
    # @yieldparam config [Configuration]
    def configure
      @configuration_mutex.synchronize do
        updated = @configuration.dup
        yield updated
        @configuration = updated
        @clients = {}
      end
      nil
    end

    # @return [ECPay::PaymentClient] the client described by `config.ecpay_payments`
    # @raise [ConfigurationError] when it has not been configured
    def ecpay_payments = configured_client(:ecpay_payments)

    # @return [ECPay::InvoiceClient] the client described by `config.ecpay_invoices`
    # @raise [ConfigurationError] when it has not been configured
    def ecpay_invoices = configured_client(:ecpay_invoices)

    # @return [NewebPay::PaymentClient] the client described by `config.newebpay_payments`
    # @raise [ConfigurationError] when it has not been configured
    def newebpay_payments = configured_client(:newebpay_payments)

    # @return [EzPay::InvoiceClient] the client described by `config.ezpay_invoices`
    # @raise [ConfigurationError] when it has not been configured
    def ezpay_invoices = configured_client(:ezpay_invoices)

    # Forgets everything set through {configure}. Meant for test suites.
    def reset_configuration!
      @configuration_mutex.synchronize do
        @configuration = Configuration.new
        @clients = {}
      end
      nil
    end

    private

    def configured_client(name)
      @configuration_mutex.synchronize { @clients[name] ||= @configuration.build(name) }
    end
  end
end
