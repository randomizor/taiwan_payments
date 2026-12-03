# frozen_string_literal: true

# Chinese and Japanese messages are written by hand at each place an error is
# raised, so it is easy to add one language and forget the other. Errors fall
# back to English rather than fail, which would hide the omission.
RSpec.describe "localized error messages" do
  lib = File.expand_path("../../lib", __dir__)

  Dir[File.join(lib, "**", "*.rb")].sort.each do |path|
    source = File.read(path)
    # errors.rb defines the mechanism and holds no messages of its own, and
    # the glossary's translations are checked entry by entry in its own spec.
    next if %w[errors.rb glossary.rb].include?(File.basename(path)) || !source.match?(/\b(zh|ja):/)

    it "gives #{path.delete_prefix("#{lib}/")} as many Japanese messages as Chinese ones" do
      expect(source.scan(/\bja:/).size).to eq(source.scan(/\bzh:/).size)
    end
  end

  it "reaches a caller in whichever language they chose" do
    invoice = -> { TaiwanPayments::Invoice.new(order_no: "A1", items: []) }
    checkout = -> { payment_client.checkout(order_no: "not valid!", amount: 100, description: "Tea", items: ["Tea"], return_url: "https://shop.test/hook") }

    [invoice, checkout].each do |failing|
      messages = %i[en zh_tw ja].map do |locale|
        TaiwanPayments.with_locale(locale, &failing)
      rescue TaiwanPayments::ValidationError => error
        error.message
      end

      expect(messages.uniq.size).to eq(3)
      expect(messages.last).to match(/[\p{Hiragana}\p{Katakana}]/)
    end
  end
end
