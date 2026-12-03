# frozen_string_literal: true

require_relative "lib/taiwan_payments/version"

Gem::Specification.new do |spec|
  spec.name = "taiwan_payments"
  spec.version = TaiwanPayments::VERSION
  spec.authors = ["Jay W"]
  spec.email = ["jay@thedevsquad.com"]

  spec.summary = "Payments and e-invoices for Taiwan: ECPay (綠界) today, NewebPay (藍新) and ezPay (簡單付) experimental."
  spec.description = <<~DESC
    Take payments and issue e-invoices (電子發票) in Taiwan from Ruby. Supports ECPay
    (綠界) payments and e-invoices. NewebPay (藍新) payments and ezPay (簡單付)
    e-invoices are experimental: built from the official manuals and tested offline,
    not yet verified against the vendors' sandboxes. No runtime dependencies, an
    optional Rails layer, signed test doubles for callbacks, errors and documentation
    in English, Traditional Chinese and Japanese, and crypto verified against the
    vendors' published test vectors.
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
    "funding_uri" => "https://buymeacoffee.com/randomizor",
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
end
