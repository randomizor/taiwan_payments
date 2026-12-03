# frozen_string_literal: true

module TaiwanPayments
  module Environment
    # Each vendor names its test environment differently (stage, test, 測試區),
    # so the common spellings are accepted instead of failing on a synonym.
    ALIASES = {
      sandbox: :sandbox, stage: :sandbox, staging: :sandbox, test: :sandbox, development: :sandbox,
      production: :production, prod: :production, live: :production
    }.freeze

    module_function

    def normalize(env)
      ALIASES.fetch(env.to_s.downcase.to_sym) do
        raise ConfigurationError.new("unknown env #{env.inspect}; use :sandbox or :production",
          zh: "未知的環境 #{env.inspect}，請使用 :sandbox 或 :production",
          ja: "不明な環境 #{env.inspect} です。:sandbox または :production を指定してください")
      end
    end
  end
end
