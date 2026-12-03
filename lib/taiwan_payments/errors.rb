# frozen_string_literal: true

module TaiwanPayments
  # Every error carries each language so an app can show the vendor's original
  # Chinese to local support staff, and English or Japanese to engineers who
  # cannot read it.
  class Error < StandardError
    attr_reader :message_en, :message_zh, :message_ja

    def initialize(message_en = nil, zh: nil, ja: nil)
      @message_en = (message_en || self.class.name).to_s
      @message_zh = (zh || @message_en).to_s
      @message_ja = (ja || @message_en).to_s
      super({zh_tw: @message_zh, ja: @message_ja}.fetch(TaiwanPayments.locale, @message_en))
    end
  end

  class ConfigurationError < Error; end

  # Raised before any network call when the vendor would reject the input.
  # Failing locally gives a readable message instead of an opaque vendor code.
  class ValidationError < Error
    attr_reader :field

    def initialize(message_en = nil, field: nil, zh: nil, ja: nil)
      @field = field
      super(message_en, zh: zh, ja: ja)
    end
  end

  # A webhook or response whose signature does not match. Treat as hostile.
  class SignatureError < Error; end

  class DecryptionError < Error; end

  # Network-level failure. The original exception is available via #cause.
  class TransportError < Error; end

  class HttpError < TransportError
    attr_reader :status, :body

    def initialize(message_en = nil, status:, body: nil, zh: nil, ja: nil)
      @status = status
      @body = body
      super(message_en, zh: zh, ja: ja)
    end
  end

  # ECPay answers HTTP 403 when a merchant polls too fast and keeps refusing
  # for about 30 minutes, so callers need to tell this apart and back off.
  class RateLimitedError < HttpError; end

  # The vendor understood the request and answered with a failure code.
  class ApiError < Error
    attr_reader :code, :provider, :raw

    # @param vendor_message [String] the vendor's own text, usually Chinese
    # @param translation [String, nil] our English rendering when the code is known
    # @param translation_ja [String, nil] our Japanese rendering when the code is known
    def initialize(code:, provider:, vendor_message:, translation: nil, translation_ja: nil, raw: nil)
      @code = code.to_s
      @provider = provider
      @raw = raw
      vendor_message = vendor_message.to_s
      english = translation || (vendor_message.empty? ? "request failed" : vendor_message)
      chinese = vendor_message.empty? ? english : vendor_message
      super("#{provider} error #{@code}: #{english}", zh: "#{provider} 錯誤 #{@code}：#{chinese}",
                                                      ja: "#{provider} エラー #{@code}：#{translation_ja || english}")
    end
  end
end
