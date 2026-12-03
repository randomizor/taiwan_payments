# frozen_string_literal: true

require "tmpdir"
require "yaml"
require_relative "../../site/builder"

# Builds the whole guide once and inspects what came out. The site has no
# server-side code, so if the files are right the site is right.
RSpec.describe GuideSite::Builder do
  site = File.expand_path("../../site", __dir__)
  config = YAML.safe_load_file(File.join(site, "config.yml"))
  locales = config.fetch("locales")
  slugs = config.fetch("navigation").flat_map { |section| section.fetch("pages") }

  before(:all) do
    @output = Dir.mktmpdir("guide-site")
    @pages = described_class.new(output: @output).build
  end

  after(:all) { FileUtils.remove_entry(@output) }

  def built(path) = File.read(File.join(@output, path))

  def html_files = Dir[File.join(@output, "**", "*.html")].sort

  it "writes every page in every language" do
    expected = locales.flat_map { |_, settings| slugs.map { |slug| [settings.fetch("path"), "#{slug}.html"].reject(&:empty?).join("/") } }

    expect(@pages.map(&:path)).to match_array(expected)
    expect(expected.map { |path| File.join(@output, path) }).to all(satisfy { |file| File.size?(file) })
  end

  it "writes what GitHub Pages needs around the pages" do
    expect(%w[404.html sitemap.xml .nojekyll assets/guide.css assets/guide.js assets/syntax.css].map { |file| File.join(@output, file) })
      .to all(satisfy { |file| File.exist?(file) })
  end

  it "leaves no unprocessed Markdown or directives behind" do
    html_files.each do |file|
      prose = File.read(file).gsub(/<pre.*?<\/pre>/m, "").gsub(/<code.*?<\/code>/m, "")

      expect(prose).not_to match(/\{\{|\}\}|GUIDESITEBLOCK|\{: ?\.|\{#|\*\*|\]\(/), "#{file.delete_prefix(@output)} still contains raw markup"
    end
  end

  it "does not print the backslash that escapes a pipe in a table" do
    expect(built("ecpay/errors.html")).to include("<code>1|OK</code>")
    html_files.each { |file| expect(File.read(file)).not_to include("\\|"), "#{file.delete_prefix(@output)} prints an escaped pipe" }
  end

  it "links only to pages, files and anchors that exist" do
    html_files.each do |file|
      next if File.basename(file) == "404.html" # absolute links by design

      File.read(file).scan(/(?:href|src)="([^"]+)"/).flatten.each do |target|
        next if target.match?(/\A[a-z][a-z0-9+.-]*:/i)

        path, anchor = target.split("#", 2)
        destination = path.empty? ? file : File.expand_path(path, File.dirname(file))
        destination = File.join(destination, "index.html") if File.directory?(destination)

        expect(File).to exist(destination), "#{file.delete_prefix(@output)} links to missing #{target}"
        next unless anchor

        expect(File.read(destination)).to include(%(id="#{anchor}")), "#{file.delete_prefix(@output)} links to missing anchor #{target}"
      end
    end
  end

  it "declares each page's language and points to its translations" do
    locales.each do |locale, settings|
      page = built(described_class.new(output: @output).page_path(locale, "ecpay/callbacks"))

      expect(page).to include(%(<html lang="#{settings.fetch("html_lang")}">))
      locales.each_value do |other|
        expect(page).to include(%(rel="alternate" hreflang="#{other.fetch("html_lang")}"))
      end
    end
  end

  it "offers every language of an example as a tab, in the same order everywhere" do
    locales.each_key do |locale|
      page = built(described_class.new(output: @output).page_path(locale, "ecpay/check-mac-value"))

      expect(page.scan(/<div class="tab-panel" data-tab="(\w+)">/).flatten).to eq(%w[shell ruby php node python go])
    end
  end

  it "explains every error code the gem knows, in every language" do
    {"ecpay/errors" => "ecpay_payment", "ecpay-invoice/errors" => "ecpay_invoice"}.each do |slug, table|
      codes = YAML.safe_load_file(File.expand_path("../../lib/taiwan_payments/error_codes/#{table}.yml", __dir__))

      locales.each_key do |locale|
        page = built(described_class.new(output: @output).page_path(locale, slug))
        shown = page.scan(/<tr><td><code>(?:TransCode )?(\w+)<\/code>/).flatten

        expect(shown).to eq(codes.keys.map { |code| code.delete_prefix("T") }), "#{locale}/#{slug} does not list the gem's codes"
      end
    end
  end

  it "explains error codes in the language of the page" do
    builder = described_class.new(output: @output)

    expect(built(builder.page_path("en", "ecpay-invoice/errors"))).to include("This order number (RelateNumber) already has an invoice.")
    expect(built(builder.page_path("zh-TW", "ecpay-invoice/errors"))).to include("這個自訂編號（RelateNumber）已經開立過發票。")
    expect(built(builder.page_path("ja", "ecpay-invoice/errors"))).to include("この注文番号（RelateNumber）の発票はすでに発行されています。")
  end

  it "has a Chinese explanation for exactly the codes the gem knows" do
    notes = YAML.safe_load_file(File.join(site, "data", "error_notes.zh-TW.yml"))

    notes.each do |table, entries|
      codes = YAML.safe_load_file(File.expand_path("../../lib/taiwan_payments/error_codes/#{table}.yml", __dir__))

      expect(entries.keys).to match_array(codes.keys)
    end
  end

  describe "the Libraries page" do
    libraries = YAML.safe_load_file(File.join(site, "data", "libraries.yml"))
    entries = libraries.fetch("languages").flat_map { |group| group.fetch("libraries") }

    # The page is a hub for other people's work in other languages. In Ruby
    # this project is the entry, and it does not advertise alternatives to itself.
    it "lists only this project under Ruby" do
      ruby = libraries.fetch("languages").find { |group| group.fetch("language") == "Ruby" }

      expect(ruby.fetch("libraries").map { |library| library.fetch("name") }).to eq(["taiwan_payments"])
    end

    it "describes every library in every language of the site" do
      entries.each do |library|
        expect(library.fetch("note").keys).to match_array(locales.keys), "#{library.fetch("name")} is missing a note"
        expect(library.fetch("url")).to start_with("https://")
        expect(%w[official community ours]).to include(library.fetch("kind"))
        expect(library.fetch("covers") - config.dig("strings", "en", "products").keys).to be_empty
      end
    end

    it "shows every library on the page" do
      page = built("libraries.html")

      entries.each { |library| expect(page).to include(%(href="#{library.fetch("url")}")) }
    end
  end

  describe "the Glossary page" do
    groups = YAML.safe_load_file(File.join(site, "data", "glossary.yml")).fetch("groups")
    terms = groups.flat_map { |group| group.fetch("terms") }

    it "gives every term in three languages, with an explanation in each" do
      terms.each do |term|
        expect(term.values_at("zh", "en", "ja")).to all(be_a(String).and(satisfy { |text| !text.empty? })), "#{term["id"]} is missing a name"
        expect(term.fetch("note").keys).to match_array(locales.keys), "#{term["id"]} is missing an explanation"
      end
    end

    it "gives every term an anchor of its own" do
      ids = terms.map { |term| term.fetch("id") } + groups.map { |group| group.fetch("id") }

      expect(ids).to all(match(/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/))
      expect(ids.uniq).to eq(ids)
    end

    it "shows every term on the page in every language of the site" do
      locales.each_key do |locale|
        page = built(described_class.new(output: @output).page_path(locale, "glossary"))

        terms.each do |term|
          expect(page).to include(%(<tr id="#{term.fetch("id")}"><td lang="zh-Hant">#{CGI.escapeHTML(term.fetch("zh"))}</td>))
          expect(page).to include(CGI.escapeHTML(term.dig("note", locale)))
        end
      end
    end

    # The gem's own glossary is the smaller of the two. Anything it explains
    # should be findable here as well.
    it "covers every concept in the gem's glossary" do
      concepts = YAML.safe_load_file(File.expand_path("../../lib/taiwan_payments/glossary/concepts.yml", __dir__)).fetch("fields")
      names = terms.map { |term| term.fetch("zh") }.join(" ")

      concepts.each_value do |concept|
        expect(names).to include(concept.fetch("zh")[/\A[^（]+/]), "the site glossary has no entry for #{concept.fetch("zh")}"
      end
    end
  end

  it "reuses the primer for the concepts page, in the language of the page" do
    builder = described_class.new(output: @output)

    expect(built(builder.page_path("en", "concepts"))).to include("The server callback is the truth.")
    expect(built(builder.page_path("zh-TW", "concepts"))).to match(/\p{Han}{4}/)
    expect(built(builder.page_path("zh-TW", "concepts"))).not_to include("The server callback is the truth.")
    expect(built(builder.page_path("ja", "concepts"))).to match(/\p{Hiragana}{2}/)
  end

  it "lists every page and its translations in the sitemap" do
    sitemap = built("sitemap.xml")

    expect(sitemap.scan("<loc>").size).to eq(locales.size * slugs.size)
    expect(sitemap).to include("<loc>#{config.fetch("url")}/</loc>", "<loc>#{config.fetch("url")}/ja/ecpay/callbacks.html</loc>")
  end

  it "builds a 404 page that works from any address" do
    page = built("404.html")

    expect(page).to include(%(href="#{config.fetch("url")}/assets/guide.css"), %(href="#{config.fetch("url")}/"))
    expect(page).not_to include(%(href="assets/))
  end

  it "links to the support page from every page" do
    html_files.each { |file| expect(File.read(file)).to include(%(href="#{config.fetch("support_url")}")) }
  end

  it "is where the project's own documents say it is" do
    root = File.expand_path("../..", __dir__)
    address = config.fetch("url")
    links = Dir[File.join(root, "*.md"), File.join(root, "docs", "**", "*.md")].flat_map do |file|
      File.read(file).scan(/\((#{Regexp.escape(address)}[^)\s]*)\)/).flatten
    end

    expect(links).not_to be_empty
    links.uniq.each do |link|
      path = link.delete_prefix(address).delete_prefix("/").sub(/#.*/, "")
      path = File.join(path, "index.html") if path.empty? || path.end_with?("/")

      expect(File).to exist(File.join(@output, path)), "a document links to #{link}, which the site does not have"
    end
  end

  describe "with a page that cannot be built" do
    # A copy of the real site with one page replaced, so that the mistake
    # under test is the only thing wrong with it.
    def build_with(markdown)
      Dir.mktmpdir("guide-site-source") do |source|
        FileUtils.cp_r(Dir[File.join(File.expand_path("../../site", __dir__), "*")], source)
        File.write(File.join(source, "content", "en", "libraries.md"), "---\ntitle: Test\ndescription: Test\n---\n\n#{markdown}\n")
        Dir.mktmpdir("guide-site-output") { |output| described_class.new(output: output, source: source).build }
      end
    end

    it "builds the copy when nothing is wrong" do
      expect(build_with("Fine.").size).to eq(locales.size * slugs.size)
    end

    it "refuses a directive it does not know" do
      expect { build_with("{{nonsense}}") }.to raise_error(GuideSite::Error, /unknown directive \{\{nonsense\}\}/)
    end

    it "refuses an example that has no files" do
      expect { build_with("{{example ecpay/missing}}") }.to raise_error(GuideSite::Error, /no example files match examples\/ecpay\/missing/)
    end

    it "refuses a sample file that does not exist" do
      expect { build_with("{{file ecpay/missing.txt}}") }.to raise_error(GuideSite::Error, /missing example file examples\/ecpay\/missing\.txt/)
    end

    it "refuses a directive buried in a sentence, which would otherwise be printed as text" do
      expect { build_with("See {{example ecpay/check_mac_value}} here.") }.to raise_error(GuideSite::Error, /line of its own/)
    end

    it "refuses a page without front matter" do
      Dir.mktmpdir("guide-site-source") do |source|
        FileUtils.cp_r(Dir[File.join(File.expand_path("../../site", __dir__), "*")], source)
        File.write(File.join(source, "content", "en", "libraries.md"), "No front matter.\n")

        expect { described_class.new(output: File.join(source, "_out"), source: source).build }.to raise_error(GuideSite::Error, /no front matter/)
      end
    end

    it "refuses a page that the navigation names but nobody wrote" do
      Dir.mktmpdir("guide-site-source") do |source|
        FileUtils.cp_r(Dir[File.join(File.expand_path("../../site", __dir__), "*")], source)
        File.delete(File.join(source, "content", "ja", "libraries.md"))

        expect { described_class.new(output: File.join(source, "_out"), source: source).build }.to raise_error(GuideSite::Error, /missing page content\/ja\/libraries\.md/)
      end
    end
  end
end
