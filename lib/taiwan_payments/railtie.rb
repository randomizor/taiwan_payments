# frozen_string_literal: true

require "rails/railtie"
require_relative "form_helper"
require_relative "webhooks"

module TaiwanPayments
  # Rails integration. Loaded only when Rails is already present, so the gem
  # keeps working, with no extra dependencies, everywhere else.
  class Railtie < ::Rails::Railtie
    initializer "taiwan_payments.form_helper" do
      ActiveSupport.on_load(:action_view) { include TaiwanPayments::FormHelper }
    end

    # Republishes the gem's events so they can be consumed like any other
    # Rails event: ActiveSupport::Notifications.subscribe("request.taiwan_payments").
    initializer "taiwan_payments.notifications" do
      TaiwanPayments::Instrumentation.subscribe do |name, payload|
        ActiveSupport::Notifications.instrument(name, payload)
      end
    end
  end
end
