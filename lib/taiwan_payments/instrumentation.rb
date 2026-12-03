# frozen_string_literal: true

module TaiwanPayments
  # A tiny pub/sub so apps can log or time vendor calls without the gem
  # depending on ActiveSupport. The Railtie forwards these events to
  # ActiveSupport::Notifications under the same names.
  module Instrumentation
    @subscribers = []
    @mutex = Mutex.new

    class << self
      # @yieldparam name [String] event name, e.g. "request.taiwan_payments"
      # @yieldparam payload [Hash] redacted details including :duration_ms
      def subscribe(&block)
        @mutex.synchronize { @subscribers << block }
        block
      end

      def unsubscribe(subscriber)
        @mutex.synchronize { @subscribers.delete(subscriber) }
      end

      def instrument(name, payload = {})
        payload = payload.dup
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        yield payload
      rescue => error
        payload[:error] = error.class.name
        raise
      ensure
        payload[:duration_ms] = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(1)
        publish(name, Redactor.call(payload))
      end

      private

      def publish(name, payload)
        @mutex.synchronize { @subscribers.dup }.each { |subscriber| subscriber.call(name, payload) }
      end
    end
  end
end
