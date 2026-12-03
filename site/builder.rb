# frozen_string_literal: true

require "cgi/escape"
require "erb"
require "fileutils"
require "pathname"
require "yaml"
require "kramdown"
require "kramdown-parser-gfm"
require "rouge"

# Builds the language-agnostic API guide into static HTML for GitHub Pages.
#
#   bundle exec rake site:build
#
# Pages are Markdown under content/<locale>/. Code does not live in a page:
# it is pulled in from examples/, so one tested file feeds every translation
# and a translator cannot break an example.
module GuideSite
  ROOT = __dir__
  REPO_ROOT = File.expand_path("..", __dir__)

  class Error < StandardError; end

  Page = Data.define(:locale, :slug, :path, :title, :nav_title, :description, :body, :headings)

  class Builder
    FRONT_MATTER = /\A---\n(.*?)\n---\n/m
    DIRECTIVE = /^\{\{(\w+)(?: +([^}\n]+?))?\}\}[ \t]*$/
    # Display order and label of each kind of example. A file named
    # check_mac_value.ruby.rb becomes the "Ruby" tab.
    TABS = {"curl" => "curl", "shell" => "Shell", "ruby" => "Ruby", "php" => "PHP", "node" => "Node.js", "python" => "Python", "go" => "Go"}.freeze
    LEXERS = {".sh" => "shell", ".rb" => "ruby", ".php" => "php", ".js" => "javascript", ".py" => "python", ".go" => "go", ".json" => "json", ".html" => "html"}.freeze

    attr_reader :config

    def initialize(output:, source: ROOT, repo_root: REPO_ROOT)
      @source = source
      @output = output
      @repo_root = repo_root
      @config = YAML.safe_load_file(File.join(source, "config.yml"))
      @layout = ERB.new(File.read(File.join(source, "layout.html.erb")), trim_mode: "-")
    end

    def locales = config.fetch("locales")

    def slugs = config.fetch("navigation").flat_map { |section| section.fetch("pages") }

    # @return [Array<Page>] every page that was written
    def build
      FileUtils.rm_rf(@output)
      FileUtils.mkdir_p(@output)
      FileUtils.cp_r(File.join(@source, "assets"), File.join(@output, "assets"))
      write("assets/syntax.css", syntax_css)

      pages.each { |page| write(page.path, View.new(self, page).render(@layout)) }
      write("404.html", View.new(self, not_found_page).render(@layout))
      write("sitemap.xml", sitemap)
      # Tells GitHub Pages to serve the files as they are instead of running Jekyll.
      write(".nojekyll", "")
      pages
    end

    def pages
      @pages ||= locales.keys.flat_map { |locale| slugs.map { |slug| page(locale, slug) } }
    end

    def find(locale, slug)
      pages.find { |page| page.locale == locale && page.slug == slug }
    end

    def strings(locale) = config.fetch("strings").fetch(locale)

    def page_path(locale, slug)
      [locales.fetch(locale).fetch("path"), "#{slug}.html"].reject(&:empty?).join("/")
    end

    # @return [String] the public address of a built file
    def absolute_url(path)
      "#{config.fetch("url")}/#{path.sub(/(\A|\/)index\.html\z/, '\1')}"
    end

    private

    def write(path, content)
      target = File.join(@output, path)
      FileUtils.mkdir_p(File.dirname(target))
      File.write(target, content)
    end

    def page(locale, slug)
      meta, markdown = source(locale, slug)
      body = html(markdown, locale, slug)
      headings = body.scan(/<h2 id="([^"]+)">(.*?)<\/h2>/m).map { |id, inner| [id, inner.gsub(/<[^>]+>/, "")] }
      Page.new(locale: locale, slug: slug, path: page_path(locale, slug), title: meta.fetch("title"),
        nav_title: meta["nav"] || meta.fetch("title"), description: meta.fetch("description"), body: body, headings: headings)
    end

    # @return [Array(Hash, String)] a page's front matter and its Markdown
    def source(locale, slug)
      name = "content/#{locale}/#{slug}.md"
      file = File.join(@source, name)
      raise Error, "missing page #{name}" unless File.exist?(file)

      text = File.read(file)
      [YAML.safe_load(text[FRONT_MATTER, 1] || raise(Error, "#{name} has no front matter")), text.sub(FRONT_MATTER, "")]
    end

    def not_found_page
      locale = locales.keys.first
      text = strings(locale).fetch("not_found")
      Page.new(locale: locale, slug: "404", path: "404.html", title: "404", nav_title: "404", description: text,
        body: "<p>#{text}</p>", headings: [])
    end

    # Directives that produce finished HTML are swapped for a marker before
    # Markdown runs and put back afterwards, so kramdown cannot reformat code.
    def html(markdown, locale, slug)
      blocks = []
      source = markdown.gsub(DIRECTIVE) do
        name = Regexp.last_match(1)
        argument = Regexp.last_match(2).to_s.strip
        next "\n#{included(argument, locale)}\n" if name == "include"

        blocks << directive(name, argument, locale)
        "\nGUIDESITEBLOCK#{blocks.size - 1}X\n"
      end

      # GitHub splits a table cell at a pipe even inside code, so the pages
      # escape it, and they are read there too. kramdown does not need the
      # escape and would print it.
      source = source.gsub(/^\|.*$/) { |row| row.gsub(/`[^`]*`/) { |code| code.gsub("\\|", "|") } }

      rendered = Kramdown::Document.new(source, input: "GFM", syntax_highlighter: "rouge", hard_wrap: false).to_html
      # A directive inside a sentence or a list item is not replaced above or
      # is not a paragraph of its own here. Either way it would reach the
      # reader as text, so stop instead.
      stray = rendered.gsub(/<(pre|code)\b.*?<\/\1>/m, "").include?("{{")
      rendered = rendered.gsub(/<p>GUIDESITEBLOCK(\d+)X<\/p>/) { blocks.fetch(Regexp.last_match(1).to_i) }
      raise Error, "content/#{locale}/#{slug}.md: a directive must stand on a line of its own" if stray || rendered.include?("GUIDESITEBLOCK")

      rendered
        .gsub(/href="(?![a-z][a-z0-9+.-]*:|#|\/)([^"#]+)\.md(#[^"]*)?"/i) { %(href="#{Regexp.last_match(1)}.html#{Regexp.last_match(2)}") }
        .gsub("<table>", %(<div class="table-wrap"><table>)).gsub("</table>", "</table></div>")
    end

    def directive(name, argument, locale)
      case name
      when "example" then example(argument, locale)
      when "file" then sample(argument)
      when "errors" then errors(argument, locale)
      when "libraries" then libraries(locale)
      when "glossary" then glossary(locale)
      when "cards" then cards(locale)
      else raise Error, "unknown directive {{#{name}}}"
      end
    end

    # Reuses a document from docs/ as a page, in the page's language when a
    # translation exists. Its links point at files that are not part of the
    # site, so they are sent to the repository instead.
    def included(path, locale)
      localized = path.sub(/\.md\z/, ".#{locale}.md")
      relative = File.exist?(File.join(@repo_root, localized)) ? localized : path
      base = "#{config.fetch("repository")}/blob/#{config.fetch("branch")}/#{File.dirname(relative)}"
      File.read(File.join(@repo_root, relative))
        .sub(/\A# .*\n/, "")
        .sub(/^.*\*\*(?:English|繁體中文|日本語)\*\*.*\n/, "")
        .gsub(/\]\((?![a-z][a-z0-9+.-]*:|#)([^)\s]+)\)/i) { "](#{base}/#{Regexp.last_match(1)})" }
    end

    def read_example(name)
      path = File.join(@source, "examples", name)
      raise Error, "missing example file examples/#{name}" unless File.exist?(path)

      File.read(path)
    end

    # One file shown as it is: a request, a response, a step of a worked
    # example. Plain text is wrapped, because signing strings are one very
    # long line and the point is to read all of it.
    def sample(name)
      language = LEXERS[File.extname(name)]
      %(<div class="sample#{" wrap" unless language}">#{code(read_example(name), language)}</div>)
    end

    def example(name, locale)
      panels = TABS.filter_map do |kind, label|
        path = Dir[File.join(@source, "examples", "#{name}.#{kind}.*")].first
        next unless path

        %(<div class="tab-panel" data-tab="#{kind}"><p class="tab-label">#{label}</p>#{code(File.read(path), LEXERS[File.extname(path)])}</div>)
      end
      raise Error, "no example files match examples/#{name}.*" if panels.empty?

      output = File.join(@source, "examples", "#{name}.out")
      if File.exist?(output)
        panels << %(<div class="output"><p class="output-label">#{h(strings(locale).fetch("output"))}</p>#{code(File.read(output), nil)}</div>)
      end
      %(<div class="example">#{panels.join}</div>)
    end

    def code(source, language)
      lexer = (language && Rouge::Lexer.find(language)) || Rouge::Lexers::PlainText
      %(<div class="highlight"><pre class="highlight"><code>#{Rouge::Formatters::HTML.new.format(lexer.lex(source))}</code></pre></div>)
    end

    # One table of vendor codes feeds the gem's error messages and this page.
    # English and Japanese come from the gem. The vendor's own message is
    # already Chinese, so the Chinese explanation lives with the site.
    def errors(table, locale)
      labels = strings(locale).fetch("errors")
      codes = YAML.safe_load_file(File.join(@repo_root, "lib", "taiwan_payments", "error_codes", "#{table}.yml"))
      notes = YAML.safe_load_file(File.join(@source, "data", "error_notes.zh-TW.yml")).fetch(table)
      rows = codes.map do |code, entry|
        meaning = (locale == "zh-TW") ? notes.fetch(code) { raise Error, "data/error_notes.zh-TW.yml has no #{table} #{code}" } : entry.fetch(locale)
        # The gem prefixes envelope codes with "T" to keep them apart from
        # RtnCode values; on the wire they are plain TransCode numbers.
        shown = code.start_with?("T") ? "TransCode #{code.delete_prefix("T")}" : code
        "<tr><td><code>#{h(shown)}</code></td><td lang=\"zh-Hant\">#{h(entry.fetch("zh"))}</td><td>#{h(meaning)}</td></tr>"
      end
      table_html(labels.values_at("code", "vendor", "meaning"), rows)
    end

    def libraries(locale)
      labels = strings(locale).fetch("libraries")
      products = strings(locale).fetch("products")
      data = YAML.safe_load_file(File.join(@source, "data", "libraries.yml"))
      groups = data.fetch("languages").map do |group|
        rows = group.fetch("libraries").map do |library|
          package = library["package"] ? %(<br><a class="package" href="#{h(library["package"].fetch("url"))}">#{h(library["package"].fetch("name"))}</a>) : ""
          covers = library.fetch("covers").map { |product| h(products.fetch(product)) }.join("<br>")
          "<tr><td><a href=\"#{h(library.fetch("url"))}\">#{h(library.fetch("name"))}</a>#{package}<br><span class=\"badge #{h(library.fetch("kind"))}\">#{h(labels.fetch(library.fetch("kind")))}</span></td>" \
            "<td>#{covers}</td><td>#{h(library.fetch("updated"))}</td><td>#{h(library.fetch("note").fetch(locale))}</td></tr>"
        end
        id = group.fetch("language").downcase.gsub(/[^a-z0-9]+/, "-").delete_suffix("-")
        note = group["note"] ? "<p>#{h(group.fetch("note").fetch(locale))}</p>" : ""
        %(<h2 id="#{id}">#{h(group.fetch("language"))}</h2>#{note}) + table_html(labels.values_at("library", "covers", "updated", "notes"), rows)
      end
      %(<p class="checked">#{h(format(labels.fetch("checked"), date: data.fetch("checked")))}</p>\n#{groups.join("\n")})
    end

    # Every row shows a term in all three languages whatever the language of
    # the page, because the page is used as a dictionary between them. Only
    # the explanation follows the page.
    def glossary(locale)
      labels = strings(locale).fetch("glossary")
      groups = YAML.safe_load_file(File.join(@source, "data", "glossary.yml")).fetch("groups").map do |group|
        rows = group.fetch("terms").map do |term|
          %(<tr id="#{h(term.fetch("id"))}"><td lang="zh-Hant">#{h(term.fetch("zh"))}</td><td lang="en">#{h(term.fetch("en"))}</td>) +
            %(<td lang="ja">#{h(term.fetch("ja"))}</td><td>#{h(term.fetch("note").fetch(locale))}</td></tr>)
        end
        %(<section><h2 id="#{h(group.fetch("id"))}">#{h(group.fetch("title").fetch(locale))}</h2>) +
          "#{table_html(labels.values_at("zh", "en", "ja", "meaning"), rows)}</section>"
      end
      %(<div class="glossary" data-filter="#{h(labels.fetch("filter"))}" data-empty="#{h(labels.fetch("empty"))}">#{groups.join("\n")}</div>)
    end

    # The home page's map of the guide, taken from the sidebar so that the
    # two cannot disagree.
    def cards(locale)
      sections = config.fetch("navigation").drop(1).map do |section|
        links = section.fetch("pages").map do |slug|
          meta, = source(locale, slug)
          %(<li><a href="#{slug}.html">#{h(meta["nav"] || meta.fetch("title"))}</a><span>#{h(meta.fetch("description"))}</span></li>)
        end
        %(<section class="card"><h3>#{h(section.fetch("title").fetch(locale))}</h3><ul>#{links.join}</ul></section>)
      end
      %(<div class="cards">#{sections.join}</div>)
    end

    def table_html(headers, rows)
      head = headers.map { |header| "<th>#{h(header)}</th>" }.join
      "<table><thead><tr>#{head}</tr></thead><tbody>#{rows.join}</tbody></table>"
    end

    def syntax_css
      light = Rouge::Theme.find("github.light").render(scope: ".highlight")
      dark = Rouge::Theme.find("github.dark").render(scope: ".highlight")
      # The themes paint their own backgrounds; the page's stylesheet owns those.
      strip = ->(css) { css.gsub(/^\s*background-color:[^;]+;\n/, "") }
      "#{strip.call(light)}\n@media (prefers-color-scheme: dark) {\n#{strip.call(dark)}\n}\n"
    end

    def sitemap
      entries = pages.map do |page|
        alternates = locales.map do |locale, settings|
          %(    <xhtml:link rel="alternate" hreflang="#{settings.fetch("html_lang")}" href="#{absolute_url(page_path(locale, page.slug))}"/>)
        end
        "  <url>\n    <loc>#{absolute_url(page.path)}</loc>\n#{alternates.join("\n")}\n  </url>"
      end
      %(<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n#{entries.join("\n")}\n</urlset>\n)
    end

    def h(text) = CGI.escapeHTML(text.to_s)
  end

  # What the layout can see.
  class View
    attr_reader :page

    def initialize(builder, page)
      @builder = builder
      @page = page
    end

    def render(layout) = layout.result(binding)

    def h(text) = CGI.escapeHTML(text.to_s)

    def config = @builder.config

    def t(key) = @builder.strings(page.locale).fetch(key)

    def html_lang = @builder.locales.fetch(page.locale).fetch("html_lang")

    def not_found? = page.slug == "404"

    # The 404 page is served for any missing address, at any depth, so it is
    # the one page that cannot use relative links.
    def link(path)
      return @builder.absolute_url(path) if not_found?

      Pathname.new(path).relative_path_from(Pathname.new(page.path).dirname).to_s
    end

    def page_link(slug, locale = page.locale) = link(@builder.page_path(locale, slug))

    def canonical = @builder.absolute_url(page.path)

    # @return [Array<Array>] [language tag, locale name, address, current?] for each translation
    def translations
      slug = not_found? ? "index" : page.slug
      @builder.locales.map do |locale, settings|
        [settings.fetch("html_lang"), settings.fetch("name"), locale, slug, locale == page.locale]
      end
    end

    def alternate_url(locale, slug) = @builder.absolute_url(@builder.page_path(locale, slug))

    def sections
      config.fetch("navigation").map do |section|
        [section.fetch("title").fetch(page.locale), section.fetch("pages").map { |slug| @builder.find(page.locale, slug) }]
      end
    end

    def neighbours
      return [nil, nil] if not_found?

      ordered = @builder.slugs
      index = ordered.index(page.slug)
      [index.positive? ? ordered[index - 1] : nil, ordered[index + 1]].map { |slug| slug && @builder.find(page.locale, slug) }
    end

    def edit_url
      "#{config.fetch("repository")}/edit/#{config.fetch("branch")}/site/content/#{page.locale}/#{page.slug}.md"
    end
  end
end
