# frozen_string_literal: true

require "yaml"

# The guide exists in three languages, and only one of them can be read by any
# one maintainer. These checks compare each translation with the English page
# by structure, so that a translation cannot quietly lose a section, change an
# example or point a link somewhere else.
RSpec.describe "guide site content" do
  site = File.expand_path("../../site", __dir__)
  config = YAML.safe_load_file(File.join(site, "config.yml"))
  slugs = config.fetch("navigation").flat_map { |section| section.fetch("pages") }
  source_locale, *translated_locales = config.fetch("locales").keys

  # What must be identical in every language version of a page.
  skeleton = lambda do |text|
    front_matter = YAML.safe_load(text[/\A---\n(.*?)\n---\n/m, 1])
    body = text.sub(/\A---\n.*?\n---\n/m, "")
    prose = body.gsub(/^```.*?^```/m, "")
    {
      front_matter_keys: front_matter.keys.sort,
      directives: body.scan(/^\{\{[^}]+\}\}$/),
      headings: prose.scan(/^(#+) .*?(\{#[\w-]+\})?$/).map { |level, id| [level.size, id] },
      fenced_code: body.scan(/^```.*?^```/m),
      inline_code: prose.scan(/`[^`\n]+`/).tally,
      # A translation may link to the translated copy of a document in the repository.
      link_targets: prose.scan(/\]\(([^)\s]+)\)/).flatten.map { |target| target.sub(/\.(?:ja|zh-TW)\.md\z/, ".md") }.tally,
      table_rows: prose.lines.grep(/\A\|/).map { |row| row.scan(/(?<!\\)\|/).size },
      callouts: prose.scan(/^\{: \.\w+\}$/)
    }
  end

  read = ->(locale, slug) { File.read(File.join(site, "content", locale, "#{slug}.md")) }

  it "has a page for every entry in the navigation, and no others" do
    config.fetch("locales").each_key do |locale|
      files = Dir[File.join(site, "content", locale, "**", "*.md")].map { |file| file.delete_prefix("#{site}/content/#{locale}/").delete_suffix(".md") }

      expect(files).to match_array(slugs), "content/#{locale} does not match the navigation in config.yml"
    end
  end

  slugs.each do |slug|
    describe "#{slug}.md" do
      english = skeleton.call(read.call(source_locale, slug))

      it "gives every second-level heading an id, so links survive translation" do
        missing = english.fetch(:headings).select { |level, id| level == 2 && id.nil? }

        expect(missing).to be_empty
      end

      translated_locales.each do |locale|
        it "has the same structure in #{locale}" do
          translation = skeleton.call(read.call(locale, slug))

          english.each_key do |part|
            expect(translation.fetch(part)).to eq(english.fetch(part)), "content/#{locale}/#{slug}.md differs from the English page in its #{part.to_s.tr("_", " ")}"
          end
        end

        it "is actually written in #{locale}" do
          text = read.call(locale, slug).sub(/\A---\n.*?\n---\n/m, "").gsub(/^```.*?^```/m, "").gsub(/`[^`\n]+`/, "")
          next if text.strip.empty? || text.strip.start_with?("{{include")

          script = (locale == "ja") ? /[\p{Hiragana}\p{Katakana}]/ : /\p{Han}/
          expect(text.scan(script).size).to be > 20
        end
      end
    end
  end
end
