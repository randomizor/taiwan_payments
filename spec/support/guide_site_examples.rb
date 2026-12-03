# frozen_string_literal: true

require "open3"
require "rbconfig"

# Runs the files under site/examples, for the specs that keep the guide site
# honest.
#
# Ruby examples always run. The others need tools that a contributor may not
# have, so they are skipped when a tool is missing, unless
# GUIDE_SITE_REQUIRE_RUNTIMES is set, as it is in CI.
module GuideSiteExamples
  ROOT = File.expand_path("../..", __dir__)
  EXAMPLES = File.join(ROOT, "site", "examples")
  COMMANDS = {
    ".sh" => ->(file) { ["bash", file] },
    ".rb" => ->(file) { [RbConfig.ruby, "-I", File.join(ROOT, "lib"), file] },
    ".php" => ->(file) { ["php", file] },
    ".js" => ->(file) { ["node", file] },
    ".py" => ->(file) { ["python3", file] },
    ".go" => ->(file) { ["go", "run", file] }
  }.freeze
  TOOLS = {".sh" => %w[bash jq openssl], ".rb" => [], ".php" => %w[php], ".js" => %w[node], ".py" => %w[python3], ".go" => %w[go]}.freeze

  def self.runnable(pattern)
    Dir[File.join(EXAMPLES, pattern)].select { |file| COMMANDS.key?(File.extname(file)) }.sort
  end

  def example_path(name) = File.join(EXAMPLES, name)

  def read_example(name) = File.read(example_path(name))

  def installed?(tool)
    ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { |directory| File.executable?(File.join(directory, tool)) }
  end

  def missing_tools(file)
    source = File.read(file)
    tools = TOOLS.fetch(File.extname(file)).dup
    tools << "curl" if source.include?("curl ")
    tools << "perl" if source.include?("perl ")
    missing = tools.reject { |tool| installed?(tool) }
    if source.include?("from cryptography") && missing.empty? && !system("python3", "-c", "import cryptography", out: File::NULL, err: File::NULL)
      missing << "the Python cryptography package"
    end
    missing
  end

  # @return [String] what the example printed
  def run_example(file, *arguments, chdir: Dir.pwd)
    missing = missing_tools(file)
    unless missing.empty?
      message = "#{File.basename(file)} needs #{missing.join(", ")}"
      ENV["GUIDE_SITE_REQUIRE_RUNTIMES"] ? raise(message) : skip(message)
    end

    output, errors, status = Open3.capture3(*COMMANDS.fetch(File.extname(file)).call(file), *arguments, chdir: chdir)
    expect(status).to be_success, "#{File.basename(file)} failed:\n#{errors}#{output}"
    output
  end

  def fields_from(sample)
    read_example(sample).lines(chomp: true).to_h { |line| line.split("=", 2) }
  end
end
