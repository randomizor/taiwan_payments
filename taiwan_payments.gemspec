# frozen_string_literal: true

require_relative "lib/taiwan_payments/version"

Gem::Specification.new do |spec|
  spec.name = "taiwan_payments"
  spec.version = TaiwanPayments::VERSION
  spec.authors = ["Jay W"]
  spec.email = ["randomjay@gmail.com"]

  spec.summary = "ECPay and NewebPay payments plus Taiwanese e-invoicing for Ruby and Rails."
  spec.description = <<~DESC
    A zero-dependency, framework-agnostic client for Taiwan's payment gateways and
    e-invoice providers (ECPay 綠界, NewebPay 藍新, ezPay 簡單付), with an optional
    Rails layer, signed webhook test doubles, bilingual (English / 繁體中文) errors
    and documentation, and crypto verified against the vendors' published test vectors.
  DESC
  spec.homepage = "https://github.com/randomizor/taiwan_payments"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "documentation_uri" => "#{spec.homepage}/blob/main/README.md",
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir[
    "lib/**/*.rb",
    "lib/**/*.yml",
    "lib/**/*.tt",
    "exe/*",
    "sig/**/*.rbs",
    "docs/**/*.md",
    "README*.md",
    "CHANGELOG.md",
    "LICENSE.txt"
  ]
  spec.bindir = "exe"
  spec.executables = ["taiwan_payments"]
  spec.require_paths = ["lib"]

  # Intentionally no runtime dependencies: everything needed (net/http, openssl,
  # json, digest) ships with Ruby, which keeps the gem safe to drop into any app.
end
