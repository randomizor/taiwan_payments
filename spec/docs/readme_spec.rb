# frozen_string_literal: true

# Documentation that does not run is a bug waiting for its first reader. The
# READMEs' Ruby examples are executed here, and every `expression # => value`
# line in them is checked against what the expression really returns.
RSpec.describe "README examples" do
  root = File.expand_path("../..", __dir__)
  block_pattern = /(<!-- runnable -->\n)?```(\w+)\n(.*?)```/m

  code_blocks = lambda do |path|
    File.read(path).scan(block_pattern).map { |runnable, language, code| {runnable: !runnable.nil?, language: language, code: code} }
  end

  # Comments are where the two languages legitimately differ.
  without_comments = lambda do |code|
    code.lines.map { |line| line.sub(/(\A|\s+)#(\s.*)?$/, "").rstrip }.reject(&:empty?)
  end

  def stub_ecpay
    payments = payment_client
    stub_request(:post, "#{ECPayHelpers::PAYMENT_HOST}/Cashier/QueryTradeInfo/V5").to_return(
      body: TaiwanPayments::Testing.ecpay_trade_query_body(payments, order_no: "ORD1001", amount: 1200, trade_no: "2612031748190001")
    )
    invoice_api = "#{ECPayHelpers::INVOICE_HOST}/B2CInvoice"
    # The second attempt to issue the same order is refused, as the README says.
    stub_request(:post, "#{invoice_api}/Issue")
      .to_return({body: invoice_fixture("issue_success")}, {body: invoice_fixture("issue_duplicate_order_no")})
    stub_request(:post, "#{invoice_api}/Invalid").to_return(body: invoice_fixture("void_success"))
    stub_request(:post, "#{invoice_api}/Allowance").to_return(body: invoice_fixture("allowance_success"))
    stub_request(:post, "#{invoice_api}/GetIssue").to_return(body: invoice_fixture("find_success"))
  end

  readmes = %w[README.md README.zh-TW.md README.ja.md]

  readmes.each do |name|
    describe name do
      blocks = code_blocks.call(File.join(root, name))

      it "has runnable examples to check" do
        expect(blocks.count { |block| block[:runnable] }).to be >= 6
      end

      it "runs, and every `# =>` shows the real result" do
        stub_ecpay
        context = Object.new.instance_eval { binding }
        checked = 0

        blocks.select { |block| block[:runnable] }.each do |block|
          context.eval(block[:code], name)
          block[:code].scan(/^\s*(.+?)\s+# => (.+)$/).each do |expression, shown|
            expect(context.eval(expression).inspect).to eq(shown), "#{name}: `#{expression}` is not #{shown}"
            checked += 1
          end
        end

        expect(checked).to be >= 20
      end

      it "contains only Ruby that parses" do
        blocks.select { |block| block[:language] == "ruby" }.each do |block|
          expect { RubyVM::InstructionSequence.compile(block[:code]) }.not_to raise_error
        end
      end
    end
  end

  it "shows the same code in every language, comments aside" do
    english, *translations = readmes.map do |name|
      code_blocks.call(File.join(root, name)).map { |block| [block[:language], block[:runnable], without_comments.call(block[:code])] }
    end

    expect(translations).to all(eq(english))
  end

  it "links only to files that exist" do
    readmes.each do |name|
      File.read(File.join(root, name)).scan(/\]\(([^)#\s]+)\)/).flatten.reject { |target| target.start_with?("http") }.each do |target|
        expect(File).to exist(File.join(root, target)), "#{name} links to missing #{target}"
      end
    end
  end
end
