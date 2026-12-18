#!/usr/bin/env ruby
# frozen_string_literal: true

#
# Assertions over the BUILT site: what a visitor and a crawler actually receive.
#
# script/lint-content.rb checks the source; this checks the output of
# `jekyll build`, for the properties neither html-proofer nor pa11y knows about.
# Today that is translation linking:
#
#   - every page that emits hreflang alternates lists itself among them, under
#     the same language as its own <html lang>;
#   - the set is RECIPROCAL: every sibling it names exists in the build and emits
#     exactly the same set back, x-default included (Google ignores one-way
#     hreflang);
#   - each language appears once, and every link is on one origin;
#   - exactly one x-default, pointing at a member of the set;
#   - the visible switcher links every sibling except the page itself, by native
#     name from _data/languages.yml, with matching `lang` and `hreflang`;
#   - a page with no alternates renders no switcher.
#
# And Project visibility on the Portfolio (_includes/project-card.html), where a
# leak cannot be taken back once a Client has seen it:
#
#   - a Private project card renders no code link (its repository is private,
#     so the link is a 404 at best);
#   - a Confidential project card renders no link off the site and no image,
#     either of which could identify a client under NDA. Links to this site's
#     own posts (Related posts) are allowed.
#
# The content linter already rejects such data. This checks the template too,
# so a card that ignores `visibility:` fails here whatever its data says.
#
# Dependency-free like the content linter, so it runs as `ruby script/check-site.rb`
# with no bundler. The HTML is our own template output, so matching on its tags
# with a regex is reliable enough, and keeps this out of the Gemfile.
#
# Usage:
#   ruby script/check-site.rb [--expect-linked PATH]... [--expect-unlinked PATH]...
#
# --expect-linked PATH fails unless PATH was built AND carries translation links;
# --expect-unlinked PATH fails unless PATH was built and carries none. Without
# them a build in which nothing is translated passes vacuously, which is exactly
# how a regression that drops every link would slip through.
#
# SITE_CHECK_ROOT points at the built site (default _site), so the checks can be
# run against fixtures — see script/test-site-checks.sh. Language names always
# come from this repo's _data/languages.yml.
#
# Exit codes: 0 clean, 1 one or more errors.
#

require "yaml"
require "uri"

REPO = File.expand_path("..", __dir__)
SITE = File.expand_path(ENV.fetch("SITE_CHECK_ROOT", File.join(REPO, "_site")))
LANGUAGES = YAML.safe_load_file(File.join(REPO, "_data", "languages.yml"))

expect_linked = []
expect_unlinked = []
args = ARGV.dup
until args.empty?
  flag = args.shift
  value = args.shift
  abort "usage: #{$PROGRAM_NAME} [--expect-linked PATH]... [--expect-unlinked PATH]..." if value.nil?
  case flag
  when "--expect-linked" then expect_linked << value
  when "--expect-unlinked" then expect_unlinked << value
  else abort "unknown option #{flag}"
  end
end

abort "no built site at #{SITE} (run `jekyll build` first)" unless File.directory?(SITE)

# The site-relative path of a built file, as the URL a visitor would request.
def url_for(file)
  rel = "/" + file.delete_prefix(SITE).delete_prefix("/")
  rel.end_with?("/index.html") ? rel.delete_suffix("index.html") : rel
end

# The built file that serves a URL path, or nil. Mirrors how GitHub Pages
# resolves /foo/, /foo and /foo.html. A path with a malformed percent-escape
# ("%zz") cannot name a file, so it is nil too, and the caller reports it as
# missing instead of the run ending with an ArgumentError. Hrefs are already
# screened by URI.parse; the paths at risk are the --expect-* arguments.
def file_for(path)
  begin
    path = URI.decode_uri_component(path)
  rescue ArgumentError
    return nil
  end
  candidates = if path.end_with?("/")
                 [File.join(SITE, path, "index.html")]
               else
                 [File.join(SITE, path), File.join(SITE, "#{path}.html"), File.join(SITE, path, "index.html")]
               end
  candidates.find { |c| File.file?(c) }
end

# Attributes of one tag, as a hash. Values are always double-quoted in our output.
def attrs(tag)
  tag.scan(/([\w:-]+)="([^"]*)"/).to_h
end

# alternates and x_defaults hold URL paths; origins the scheme://host:port each
# link was on. problems are defects found while reading the tags themselves.
Page = Struct.new(:file, :url, :html_lang, :alternates, :x_defaults, :origins, :switcher, :problems)

def parse(file)
  html = File.read(file, encoding: "UTF-8")
  html_lang = html[/<html\b[^>]*\blang="([^"]*)"/, 1]

  alternates = {}
  x_defaults = []
  origins = []
  problems = []
  html.scan(/<link\b[^>]*>/).each do |tag|
    a = attrs(tag)
    next unless a["rel"] == "alternate" && a["hreflang"]

    lang = a["hreflang"]
    begin
      uri = URI.parse(a["href"].to_s)
    rescue URI::InvalidURIError
      problems << "hreflang=\"#{lang}\" has a malformed href #{a['href'].inspect}"
      next
    end
    if uri.path.to_s.empty?
      problems << "hreflang=\"#{lang}\" has no usable href"
      next
    end
    origins << "#{uri.scheme}://#{uri.host}:#{uri.port}"
    if lang == "x-default"
      x_defaults << uri.path
    elsif alternates.key?(lang)
      problems << "hreflang=\"#{lang}\" appears more than once"
    else
      alternates[lang] = uri.path
    end
  end

  nav = html[%r{<nav\b[^>]*class="post-translations"[^>]*>.*?</nav>}m]
  switcher = nav&.scan(%r{<a\b([^>]*)>(.*?)</a>}m)&.map { |a, text| attrs(a).merge("text" => text.strip) }

  Page.new(file, url_for(file), html_lang, alternates, x_defaults, origins.uniq, switcher, problems)
end

pages = Dir.glob(File.join(SITE, "**", "*.html")).sort.to_h { |f| [f, parse(f)] }
errors = []
report = ->(page, msg) { errors << "#{page.url}: #{msg}" }

pages.each_value do |page|
  page.problems.each { |p| report.(page, p) }
  report.(page, "hreflang links span several origins: #{page.origins.sort.join(', ')}") if page.origins.size > 1

  if page.alternates.empty?
    report.(page, "has a translation switcher but no hreflang alternates") if page.switcher
    report.(page, "has an x-default but no hreflang alternates") unless page.x_defaults.empty?
    next
  end

  own = page.alternates[page.html_lang]
  unless own && file_for(own) == page.file
    report.(page, "hreflang set does not list this page under its own <html lang=\"#{page.html_lang}\">")
  end

  if page.x_defaults.size != 1
    report.(page, "expected exactly one x-default, found #{page.x_defaults.size}")
  elsif !page.alternates.value?(page.x_defaults.first)
    report.(page, "x-default #{page.x_defaults.first} is not one of its alternates")
  end

  page.alternates.each do |lang, path|
    report.(page, "hreflang=\"#{lang}\" is not a language in _data/languages.yml") unless LANGUAGES.key?(lang)

    target = file_for(path)
    if target.nil?
      report.(page, "hreflang=\"#{lang}\" points at #{path}, which is not in the build")
      next
    end
    next if target == page.file

    other = pages[target]
    if other.nil?
      report.(page, "hreflang=\"#{lang}\" points at #{path}, which is not an HTML page")
    elsif other.alternates != page.alternates || other.x_defaults != page.x_defaults || other.origins != page.origins
      report.(page, "not reciprocal with #{path}: it lists #{other.alternates.sort.to_h} (x-default #{other.x_defaults}), " \
                 "this lists #{page.alternates.sort.to_h} (x-default #{page.x_defaults})")
    end
  end

  # The switcher is for humans: every sibling but this page, by native name.
  expected = page.alternates.reject { |_lang, path| file_for(path) == page.file }
  if page.switcher.nil?
    report.(page, "has hreflang alternates but no translation switcher")
    next
  end
  links = page.switcher.to_h { |link| [link["hreflang"], link] }
  unless links.keys.sort == expected.keys.sort && links.size == page.switcher.size
    report.(page, "switcher links #{page.switcher.map { |l| l['hreflang'] }.sort}, expected #{expected.keys.sort}")
    next
  end
  links.each do |lang, link|
    report.(page, "switcher link for #{lang} has lang=\"#{link['lang']}\"") unless link["lang"] == lang
    report.(page, "switcher link for #{lang} points at #{link['href']}, expected #{expected[lang]}") unless link["href"] == expected[lang]
    name = LANGUAGES.dig(lang, "name")
    report.(page, "switcher link for #{lang} reads #{link['text'].inspect}, expected #{name.inspect}") unless link["text"] == name
  end
end

# --- Project visibility ------------------------------------------------------
cards = Hash.new(0)
pages.each_value do |page|
  html = File.read(page.file, encoding: "UTF-8")
  html.scan(%r{<article\b([^>]*)>(.*?)</article>}m) do |open_attrs, body|
    card = attrs(open_attrs)
    next unless card["class"].to_s.split.include?("project-card")

    visibility = card["data-visibility"]
    cards[visibility] += 1
    links = body.scan(/<a\b[^>]*>/).map { |tag| attrs(tag) }
    case visibility
    when "private"
      if links.any? { |link| link["data-link-type"] == "code" }
        report.(page, "Private project card #{card['id']} renders a code link")
      end
    when "confidential"
      if links.any? { |link| !link["href"].to_s.start_with?("/", "#") }
        report.(page, "Confidential project card #{card['id']} renders a link off this site")
      end
      report.(page, "Confidential project card #{card['id']} renders an image") if body.match?(/<img\b/)
    end
  end
end

page_at = ->(path) { (f = file_for(path)) && pages[f] }
expect_linked.each do |path|
  page = page_at.(path)
  if page.nil? then errors << "#{path}: expected in the build, but it is missing"
  elsif page.alternates.empty? then errors << "#{path}: expected translation links, found none"
  end
end
expect_unlinked.each do |path|
  page = page_at.(path)
  if page.nil? then errors << "#{path}: expected in the build, but it is missing"
  elsif !page.alternates.empty? || page.switcher then errors << "#{path}: expected no translation links, found some"
  end
end

linked = pages.values.count { |p| !p.alternates.empty? }
if errors.empty?
  card_counts = %w[public private confidential].map { |v| "#{cards[v]} #{v}" }.join(", ")
  puts "site check: #{pages.size} pages, #{linked} with translation links, all consistent; " \
       "Project cards #{card_counts}, none leaking"
  exit 0
end

warn errors.map { |e| "error: #{e}" }
warn "site check: #{errors.size} error(s)"
exit 1
