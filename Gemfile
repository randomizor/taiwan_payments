# frozen_string_literal: true

source "https://rubygems.org"

gemspec

# The gem itself never depends on Rails. railties is here only so the optional
# Rails layer can be exercised; CI sets RAILS_VERSION to cover each release.
rails_version = ENV["RAILS_VERSION"]
gem "railties", rails_version ? "~> #{rails_version}.0" : ">= 7.1"

gem "rake", "~> 13.0"
gem "rspec", "~> 3.13"
gem "webmock", "~> 3.23"
gem "simplecov", "~> 0.22", require: false
gem "standard", "~> 1.40"

# Build the guide site under site/. The gem itself never loads these.
gem "kramdown", "~> 2.5"
gem "kramdown-parser-gfm", "~> 1.1"
gem "rouge", "~> 4.5"
