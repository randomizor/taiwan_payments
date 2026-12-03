# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "standard/rake"

RSpec::Core::RakeTask.new(:spec)

task default: %i[spec standard]

namespace :docs do
  desc "Regenerate docs/glossary from lib/taiwan_payments/glossary/*.yml"
  task :glossary do
    require_relative "lib/taiwan_payments/glossary"

    TaiwanPayments::Glossary::TABLES.each_key do |name|
      path = File.join(__dir__, "docs", "glossary", TaiwanPayments::Glossary.file_name(name))
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, TaiwanPayments::Glossary.markdown(name))
      puts "wrote #{path}"
    end
  end
end
