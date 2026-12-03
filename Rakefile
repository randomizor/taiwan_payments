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

    TaiwanPayments::Glossary::TABLES.keys.product(%i[en ja]).each do |name, locale|
      path = File.join(__dir__, "docs", "glossary", TaiwanPayments::Glossary.file_name(name, locale))
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, TaiwanPayments::Glossary.markdown(name, locale))
      puts "wrote #{path}"
    end
  end
end

namespace :site do
  desc "Build the guide site from site/ into _site/"
  task :build do
    require_relative "site/builder"

    output = File.join(__dir__, "_site")
    pages = GuideSite::Builder.new(output: output).build
    puts "wrote #{pages.size} pages to #{output}"
  end
end
