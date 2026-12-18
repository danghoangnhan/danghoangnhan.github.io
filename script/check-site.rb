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
#   - a page with no alternates renders no switcher;
#   - og:locale is the locale _data/languages.yml gives the page's <html lang>.
#
# And the Portfolio's language versions:
#
#   - a Project card on a translated Portfolio page that shows the same summary
#     as the English page's card is an English fallback: its text is marked
#     lang="en" and it carries the "shown in English" notice in the page's
#     language. A card whose text differs is a translation and carries neither;
#   - the Work menu item reads the page language's nav_label from
#     _data/portfolio/strings.yml on a Portfolio page or Case study, and English
#     everywhere else.
#
# And the Case studies (_layouts/case-study.html):
#
#   - a Case study links back to the Portfolio page in its own language, and
#     carries the Inquiry call to action;
#   - a Project card's Case study link goes to a Case study that was built, in
#     the card's own language. A vi card sending a Client to the English Case
#     study is the half-translated evidence the content lint is there to stop.
#
# A Case study's <html lang>, og:locale, switcher and reciprocal hreflang are
# held by the translation checks above, like any other translated page; CI
# passes each one with --expect-linked so that a lost `ref:` cannot pass.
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
PORTFOLIO_STRINGS = YAML.safe_load_file(File.join(REPO, "_data", "portfolio", "strings.yml"))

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

# Visible text of an HTML fragment: tags dropped, whitespace collapsed.
def text_of(fragment)
  fragment.to_s.gsub(/<[^>]*>/, " ").gsub(/\s+/, " ").strip
end

# The first element in `html` with class `name`: its attributes and its text.
def element(html, name)
  match = html.match(%r{<(\w+)\b([^>]*\bclass="(?:[^"]*\s)?#{Regexp.escape(name)}(?:\s[^"]*)?"[^>]*)>(.*?)</\1\s*>}m)
  match && attrs(match[2]).merge("text" => text_of(match[3]))
end

# Whether an href stays on this site: a root-relative path or a fragment. A
# protocol-relative "//host/" also starts with "/", but it names another host.
def on_site?(href)
  href = href.to_s
  href.start_with?("#") || (href.start_with?("/") && !href.start_with?("//"))
end

# Attributes of one tag, as a hash. Values are always double-quoted in our output.
def attrs(tag)
  tag.scan(/([\w:-]+)="([^"]*)"/).to_h
end

# alternates and x_defaults hold URL paths; origins the scheme://host:port each
# link was on. problems are defects found while reading the tags themselves.
Page = Struct.new(:file, :url, :html_lang, :og_locale, :alternates, :x_defaults, :origins, :switcher, :problems,
                  :portfolio, :nav_work, :cards, :case_study, :back_link, :cta)

def parse(file)
  html = File.read(file, encoding: "UTF-8")
  html_lang = html[/<html\b[^>]*\blang="([^"]*)"/, 1]
  og_locale = html[/<meta\b[^>]*\bproperty="og:locale"[^>]*\bcontent="([^"]*)"/, 1]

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

  # Project cards by id: the fallback notice, and the summary and Role, the text
  # a translation replaces; its visibility, links and whether it shows an image,
  # for the leak checks; and its Case study link.
  cards = {}
  html.scan(%r{<article\b([^>]*)>(.*?)</article>}m).each do |tag, body|
    a = attrs(tag)
    next unless a["class"].to_s.split.include?("project-card")

    id = a["id"].to_s.delete_prefix("project-")
    links = body.scan(/<a\b[^>]*>/).map { |link| attrs(link) }
    case_study_link = links.find { |link| link["data-link-type"] == "case-study" }
    cards[id] = { "element_id" => a["id"],
                  "visibility" => a["data-visibility"],
                  "links" => links,
                  "image" => body.match?(/<img\b/),
                  "notice" => element(body, "project-card__fallback"),
                  "text" => %w[project-card__summary project-card__role].filter_map { |c| element(body, c) },
                  "case_study" => case_study_link && case_study_link["href"] }
  end

  main_nav = html[%r{<nav\b[^>]*aria-label="Main"[^>]*>.*?</nav>}m].to_s
  work_link = main_nav.scan(%r{<a\b([^>]*)>(.*?)</a\s*>}m).find { |a, _| attrs(a)["href"].to_s.end_with?("/work/") }
  nav_work = work_link && text_of(work_link[1])
  portfolio = html.match?(/<section\b[^>]*class="portfolio"/)
  case_study = html.match?(/<section\b[^>]*class="case-study"/)
  back_link = element(html, "case-study__back")
  cta = html.match?(%r{<section\b[^>]*class="portfolio-cta"[^>]*>.*?href="mailto:}m)

  Page.new(file, url_for(file), html_lang, og_locale, alternates, x_defaults, origins.uniq, switcher, problems,
           portfolio, nav_work, cards, case_study, back_link && back_link["href"], cta)
end

pages = Dir.glob(File.join(SITE, "**", "*.html")).sort.to_h { |f| [f, parse(f)] }
errors = []
report = ->(page, msg) { errors << "#{page.url}: #{msg}" }

pages.each_value do |page|
  page.problems.each { |p| report.(page, p) }

  # og:locale is what a link preview believes the page's language is, and Open
  # Graph wants the language_TERRITORY form from _data/languages.yml. A page
  # that set `lang: vi` but kept the site default locale says en_US to every
  # share, while telling a screen reader it is Vietnamese.
  expected_locale = LANGUAGES.dig(page.html_lang, "locale")
  if page.og_locale && expected_locale && page.og_locale != expected_locale
    report.(page, "og:locale #{page.og_locale} does not match <html lang=\"#{page.html_lang}\">, expected #{expected_locale}")
  end

  # The Work menu item speaks the Portfolio page's language, and only there:
  # the rest of the site chrome is English, and a localised label on a blog
  # post would be one foreign word in an English menu.
  if page.nav_work
    label_lang = page.portfolio || page.case_study ? page.html_lang : "en"
    expected_label = PORTFOLIO_STRINGS.dig(label_lang, "nav_label")
    if expected_label && page.nav_work != expected_label
      report.(page, "the Work menu item reads #{page.nav_work.inspect}, expected #{expected_label.inspect}")
    end
  end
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

# Project cards against the English version of the same Portfolio page. The
# English page is the reference: a card whose summary matches it is showing
# English, which a reader of another language must be told about and a screen
# reader must pronounce as English (lang="en").
pages.each_value do |page|
  next if page.cards.empty? || page.html_lang == "en"

  english = (path = page.alternates["en"]) && (f = file_for(path)) && pages[f]
  next unless english

  notice = PORTFOLIO_STRINGS.dig(page.html_lang, "fallback_notice")
  page.cards.each do |id, card|
    reference = english.cards[id]
    next unless reference

    shows_english = card["text"].map { |t| t["text"] } == reference["text"].map { |t| t["text"] }
    marked_english = !card["text"].empty? && card["text"].all? { |t| t["lang"] == "en" }
    if card["notice"].nil?
      report.(page, "card #{id} shows English text without the \"shown in English\" notice") if shows_english
    elsif !shows_english
      report.(page, "card #{id} has the \"shown in English\" notice, but shows a translation")
    elsif !marked_english
      report.(page, "card #{id} has the \"shown in English\" notice, but its text is not marked lang=\"en\"")
    elsif notice && card["notice"]["text"] != notice
      report.(page, "card #{id}: the notice reads #{card['notice']['text'].inspect}, expected #{notice.inspect}")
    end
  end
end

# --- Project visibility ------------------------------------------------------
cards_by_visibility = Hash.new(0)
pages.each_value do |page|
  page.cards.each_value do |card|
    cards_by_visibility[card["visibility"]] += 1
    case card["visibility"]
    when "private"
      if card["links"].any? { |link| link["data-link-type"] == "code" }
        report.(page, "Private project card #{card['element_id']} renders a code link")
      end
    when "confidential"
      if card["links"].any? { |link| !on_site?(link["href"]) }
        report.(page, "Confidential project card #{card['element_id']} renders a link off this site")
      end
      report.(page, "Confidential project card #{card['element_id']} renders an image") if card["image"]
    end
  end
end

page_at = ->(path) { (f = file_for(path)) && pages[f] }

# --- Case studies --------------------------------------------------------------
# A Case study is where a convinced Client either writes or goes back to browse,
# so it must offer both, in the Client's language. And a card's Case study link
# must arrive at one, in the language the Client was reading.
pages.each_value do |page|
  if page.case_study
    if page.back_link.nil?
      report.(page, "Case study has no link back to the Portfolio")
    elsif (portfolio = page_at.(page.back_link)).nil? || !portfolio.portfolio
      report.(page, "the link back to the Portfolio points at #{page.back_link}, which is not a Portfolio page")
    elsif portfolio.html_lang != page.html_lang
      report.(page, "the link back to the Portfolio points at #{page.back_link}, which is in #{portfolio.html_lang}, not #{page.html_lang}")
    end
    report.(page, "Case study has no call to action (a mailto: link in .portfolio-cta)") unless page.cta
  end

  page.cards.each do |id, card|
    href = card["case_study"] or next
    target = page_at.(href)
    if target.nil?
      report.(page, "card #{id} links to the Case study #{href}, which is not in the build")
    elsif !target.case_study
      report.(page, "card #{id} links to the Case study #{href}, which is not a Case study")
    elsif target.html_lang != page.html_lang
      report.(page, "card #{id} links to the Case study #{href}, which is in #{target.html_lang}, not #{page.html_lang}")
    end
  end
end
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
  card_counts = %w[public private confidential].map { |v| "#{cards_by_visibility[v]} #{v}" }.join(", ")
  puts "site check: #{pages.size} pages, #{linked} with translation links, all consistent; " \
       "Project cards #{card_counts}, none leaking"
  exit 0
end

warn errors.map { |e| "error: #{e}" }
warn "site check: #{errors.size} error(s)"
exit 1
