# frozen_string_literal: true

# Cheap checks that keep the prose honest: examples must at least be valid
# Ruby, and links between pages must lead somewhere.
RSpec.describe "documentation" do
  root = File.expand_path("../..", __dir__)
  pages = Dir[File.join(root, "*.md"), File.join(root, "docs", "**", "*.md")].sort

  it "covers the pages the README promises" do
    expect(pages.map { |page| page.delete_prefix("#{root}/") }).to include(
      "README.md", "README.zh-TW.md", "README.ja.md", "CHANGELOG.md", "CONTRIBUTING.md", "SECURITY.md",
      "docs/taiwan-payments-101.md", "docs/taiwan-payments-101.zh-TW.md", "docs/taiwan-payments-101.ja.md",
      "docs/ecpay-payments.md", "docs/ecpay-invoices.md", "docs/newebpay-payments.md", "docs/ezpay-invoices.md",
      "docs/webhooks.md", "docs/rails.md", "docs/testing.md", "docs/sandbox-setup.md"
    )
  end

  pages.each do |page|
    name = page.delete_prefix("#{root}/")

    describe name do
      text = File.read(page)

      it "contains only Ruby that parses" do
        text.scan(/```ruby\n(.*?)```/m).flatten.each do |code|
          expect { RubyVM::InstructionSequence.compile(code) }.not_to raise_error, "#{name} has an example that does not parse:\n#{code}"
        end
      end

      it "links only to files that exist" do
        targets = text.scan(/\]\(([^)#\s]+)(?:#[^)]*)?\)/).flatten.reject { |target| target.match?(/\A(https?:|mailto:)/) }

        targets.each do |target|
          expect(File).to exist(File.expand_path(target, File.dirname(page))), "#{name} links to missing #{target}"
        end
      end
    end
  end

  it "keeps every version of the primer in step, section for section" do
    english, *translations = %w[taiwan-payments-101.md taiwan-payments-101.zh-TW.md taiwan-payments-101.ja.md].map do |file|
      File.read(File.join(root, "docs", file)).lines.grep(/\A#+ /).map { |heading| heading[/\A#+/] }
    end

    expect(translations).to all(eq(english))
  end

  it "does not print anything that looks like a production secret" do
    public_test_keys = %w[pwFHCqoQZGmho4w6 EkRm7iFT261dpevs ejCk326UnaZWKisg q9jcZX8Ib9LM8wYk]

    pages.each do |page|
      keys = File.read(page).scan(/\b(?=[A-Za-z0-9]*\d)(?=[A-Za-z0-9]*[a-z])(?=[A-Za-z0-9]*[A-Z])[A-Za-z0-9]{16}\b/)

      expect(keys - public_test_keys).to eq([]), "#{page} contains a 16-character key that is not one of ECPay's public test keys"
    end
  end
end
