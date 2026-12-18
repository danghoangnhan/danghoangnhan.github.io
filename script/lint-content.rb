#!/usr/bin/env ruby
# frozen_string_literal: true

#
# Content lint for _posts, and for the Portfolio Project data in _data/portfolio/.
#
# Every check here corresponds to a defect that shipped to production and stayed
# there, invisible to the existing CI. That check is `jekyll build` plus
# `html-proofer --disable-external`, which can tell you a link is broken and
# nothing else: not that a post is empty, not that its title describes a different
# article, not that all 25 posts share one meta description. Those are the bugs
# this site actually had.
#
# The Portfolio checks at the end are the one exception: they guard data that
# had not shipped yet when they were written, because Liquid renders a missing
# Project field as silence and a Client sees only a half-empty card.
#
# Deliberately dependency-free — plain Ruby and a hand-rolled front-matter parse,
# so `ruby script/lint-content.rb` works without bundler and adds nothing to the
# Gemfile.
#
# Exit codes: 0 clean, 1 one or more errors.
#

require "yaml"
require "set"

# CONTENT_LINT_ROOT lets the checks be pointed at a fixture tree, which is how
# they are tested — a linter nobody has ever seen fail is not a guardrail.
ROOT = ENV.fetch("CONTENT_LINT_ROOT", File.expand_path("..", __dir__))
POSTS = File.join(ROOT, "_posts")

# Body text below this is a stub, not an article. Measured in characters. The four posts deleted in this
# pass measured 0, 23, 46 and 66 characters; the shortest real post is ~890.
MIN_BODY_CHARS = 400

# Widget names assets/js/viz.js can render. Must match the WIDGETS table there.
VIZ_TYPES = %w[shape convolution pooling iou nms filter].freeze

# A Project's `visibility:` (glossary: public, Private project, Confidential
# project). Absent means public.
VISIBILITIES = %w[public private confidential].freeze

# Languages that may appear in `lang:`, and the locale each one requires.
LOCALES = YAML.safe_load_file(File.join(ROOT, "_data", "languages.yml"))

Failure = Struct.new(:file, :message)
failures = []
warnings = []

# Every @entry{key, ...} in the shared bibliography.
#
# Parsed with a regex rather than bibtex-ruby on purpose: this script is
# deliberately dependency-free so `ruby script/lint-content.rb` runs without
# bundler, and the only thing needed here is the key.
#
# Empty when the file is absent, which is not an error — the cite check below is
# skipped in that case rather than failing every post at once.
BIB = File.join(ROOT, "_bibliography", "references.bib")
BIB_KEYS = if File.exist?(BIB)
             File.read(BIB, encoding: "UTF-8").scan(/^@\w+\s*\{\s*([^,\s]+)\s*,/).flatten.to_set
           else
             Set.new
           end

def split_front_matter(raw)
  # A UTF-8 BOM is invisible in an editor and Jekyll copes with it, but it makes
  # `start_with?("---")` false and the whole file look like it has no front
  # matter. Strip it rather than reporting a bogus error.
  raw = raw.sub(/\A﻿/, "")
  return [nil, raw] unless raw.start_with?("---")

  parts = raw.split(/^---\s*\R?$/, 3)
  return [nil, raw] if parts.length < 3

  # Malformed YAML used to escape as a bare Psych backtrace, which aborted the run
  # and hid every remaining check behind one bad file. Report it as what it is.
  begin
    [YAML.safe_load(parts[1], permitted_classes: [Date, Time]) || {}, parts[2]]
  rescue Psych::SyntaxError => e
    [:invalid, e.message]
  end
end

# What is wrong with a document's `lang:` and `locale:` pair: an undefined
# language, or a locale other than the one _data/languages.yml gives it.
def lang_locale_problems(front)
  lang = front["lang"].to_s.strip
  problems = []
  problems << "lang: #{lang} is not a key in _data/languages.yml" unless LOCALES.key?(lang)
  expected = LOCALES.dig(lang, "locale")
  actual = front["locale"].to_s.strip
  if expected && actual != expected
    problems << "lang: #{lang} requires locale: #{expected} (found #{actual.empty? ? 'nothing' : actual})"
  end
  problems
end

posts = Dir.glob(File.join(POSTS, "*.{md,markdown}")).sort
abort "no posts found under #{POSTS}" if posts.empty?

titles = Hash.new { |h, k| h[k] = [] }
# Each post's slug, which is how a Project names its Related posts. Jekyll takes
# it from the filename after the date, unless front matter sets `slug:`.
post_slugs = Set.new

posts.each do |path|
  name = File.basename(path)
  raw = File.read(path, encoding: "UTF-8")

  front, body = split_front_matter(raw)

  if front == :invalid
    failures << Failure.new(name, "front matter is not valid YAML: #{body.to_s.lines.first.to_s.strip}")
    next
  end

  if front.nil?
    failures << Failure.new(name, "no YAML front matter")
    next
  end

  post_slugs << (front["slug"] || name.sub(/\A\d{4}-\d{2}-\d{2}-/, "").sub(/\.[^.]+\z/, "")).to_s

  # --- a post has to actually say something -------------------------------
  #
  # _posts/2023-03-03-generic.md was front matter and nothing else for two years.
  # It was `hidden: true`, so no listing showed it — but series-nav.html linked
  # every reader of the CNN course straight at it, and they got a title, a
  # featured image, a comment thread and no article.
  stripped = body.to_s.strip
  if stripped.length < MIN_BODY_CHARS
    failures << Failure.new(name, "body is #{stripped.length} characters; a post needs at least #{MIN_BODY_CHARS}")
  end

  # --- title ---------------------------------------------------------------
  title = front["title"].to_s.strip
  if title.empty?
    failures << Failure.new(name, "no title")
  else
    titles[title.downcase] << name
  end

  # --- description ---------------------------------------------------------
  #
  # Without one, jekyll-seo-tag falls back to site.description, so every post
  # presents Google and every social preview with the same sentence. All 25 posts
  # did exactly that.
  desc = front["description"].to_s.strip
  if desc.empty?
    failures << Failure.new(name, "no description: (feeds meta description, og:description, the RSS summary and the post card)")
  elsif desc.length < 50
    warnings << Failure.new(name, "description is only #{desc.length} characters; ~120-160 reads best in search results")
  end

  # --- one h1 per page -----------------------------------------------------
  #
  # _layouts/post.html renders `title:` as the article's h1. An `# ` heading in
  # the body makes a second one, directly under the first, usually saying almost
  # the same thing. 18 of 29 posts did this.
  # Fenced code is skipped: a shell snippet whose comments start with "# " is not
  # a heading, and flagging it would fail CI on a perfectly good post.
  in_fence = false
  h1 = stripped.lines.find do |l|
    in_fence = !in_fence if l.start_with?("```", "~~~")
    !in_fence && l.start_with?("# ")
  end
  if h1
    failures << Failure.new(name, "body starts a level-1 heading (#{h1.strip.inspect}); the layout already renders title: as the h1 — use ##")
  end

  # --- image ---------------------------------------------------------------
  # The leading slash is load-bearing, which is why this checks the SHAPE of the
  # value and not just that the file exists.
  #
  # jekyll-seo-tag's ImageDrop only calls absolute_url directly when the path
  # starts with "/". Otherwise it does File.join(page.url, path) first, so
  # `image: assets/images/cnn1.png` on /poolinglayers/ emits
  # https://…/poolinglayers/assets/images/cnn1.png — a 404, on og:image,
  # twitter:image and the BlogPosting JSON-LD alike. Every post on this site had
  # that shape, so every social preview was a broken image, and an existence check
  # against the source tree passed on all of them because the FILE is fine; it is
  # the emitted URL that is wrong.
  image = front["image"].to_s.strip
  if image.empty?
    warnings << Failure.new(name, "no image:; jekyll-seo-tag reads page.image only, so this post emits no og:image at all")
  elsif image.end_with?(".svg")
    failures << Failure.new(name, "image: is an SVG; og:image is not rendered as SVG by Facebook, LinkedIn or X, so the post previews blank")
  elsif image.start_with?("http")
    # An absolute URL is emitted verbatim; nothing local to check.
  elsif !image.start_with?("/")
    failures << Failure.new(name, "image: #{image} needs a leading slash, or jekyll-seo-tag resolves it against the post's own URL and og:image 404s")
  elsif !File.exist?(File.join(ROOT, image.sub(%r{\A/}, "")))
    failures << Failure.new(name, "image: #{image} does not exist")
  end

  # --- language and locale travel together ---------------------------------
  #
  # jekyll-seo-tag builds og:locale as `page.locale || site.locale || page.lang`,
  # and Open Graph wants language_TERRITORY. A post with `lang: vi` and no
  # `locale:` ships the invalid `og:locale: vi`. The right value is already in
  # _data/languages.yml.
  lang_locale_problems(front).each { |m| failures << Failure.new(name, m) } unless front["lang"].to_s.strip.empty?

  # --- citations resolve ---------------------------------------------------
  #
  # jekyll-scholar renders an unknown key as the literal text "(missing
  # reference)" and returns. No link, no anchor, no warning, exit 0 — and
  # html-proofer sees nothing wrong because no broken href was ever emitted. A
  # typo'd or renamed key therefore ships to production looking like prose.
  #
  # Keys are case-sensitive: BibTeX::Bibliography looks them up in a String-keyed
  # Hash, so `{% cite He2016resnet %}` misses `@inproceedings{he2016resnet, ...}`.
  unless BIB_KEYS.empty?
    body.to_s.scan(/\{%-?\s*cite\s+([^%]+?)\s*-?%\}/) do |match|
      # One tag may cite several keys: {% cite a b c %}. Trailing --options are
      # not keys.
      match[0].split(/\s+/).reject { |k| k.start_with?("--") }.each do |key|
        next if BIB_KEYS.include?(key)

        failures << Failure.new(name, "{% cite #{key} %} is not a key in _bibliography/references.bib (renders as \"(missing reference)\")")
      end
    end
  end

  # --- a bibliography with nothing in it -----------------------------------
  #
  # {% bibliography --cited %} on a post that cites nothing renders
  # <ol class="bibliography"></ol> — an empty list under a "References" heading.
  # Valid HTML, invisible to html-proofer, and it looks like the references
  # failed to load. Upstream has an open issue asking for it to be suppressible;
  # until then the fix is to not write the heading.
  has_bibliography = body.to_s.match?(/\{%-?\s*bibliography/)
  has_cite = body.to_s.match?(/\{%-?\s*cite\s/)
  if has_bibliography && !has_cite
    failures << Failure.new(name, "has {% bibliography %} but no {% cite %}; it renders an empty <ol> under the References heading")
  end

  # --- math and diagrams are opt-in ----------------------------------------
  #
  # KaTeX and Mermaid each load only when the post sets its flag, and both fail
  # soft: KaTeX is configured `throwOnError: false`, and an unconverted Mermaid
  # fence is just a code block. So a post that uses either and forgets the flag
  # builds clean, passes html-proofer, and ships showing raw TeX or raw
  # `flowchart LR` to readers. Nothing else in CI looks at this.
  #
  # Fenced code is skipped for the same reason the h1 check skips it: a shell
  # snippet costing `$$5.00` is not display math, and a ```mermaid fence is the
  # thing being looked for, not evidence of one.
  in_fence = false
  fence_lang = nil
  math_delims = 0
  has_mermaid_fence = false
  has_viz_fence = false
  viz_types = []
  stripped.each_line do |line|
    if line.start_with?("```", "~~~")
      if in_fence
        in_fence = false
        fence_lang = nil
      else
        in_fence = true
        fence_lang = line.strip.delete_prefix("```").delete_prefix("~~~").strip.downcase
        has_mermaid_fence = true if fence_lang == "mermaid"
        has_viz_fence = true if fence_lang == "viz"
      end
      next
    end
    # Collect the `type:` of each viz block so an unknown one can be reported.
    viz_types << Regexp.last_match(1).strip if in_fence && fence_lang == "viz" && line =~ /^\s*type:\s*(\S+)/
    math_delims += line.scan("$$").length unless in_fence
  end

  if math_delims.odd?
    failures << Failure.new(name, "odd number of $$ delimiters (#{math_delims}); one of them is unclosed and will render as literal text")
  end

  uses_math = math_delims.positive?
  if uses_math && !front["katex"]
    failures << Failure.new(name, "body uses $$ math but front matter has no `katex: true`; KaTeX never loads and the formulas ship as raw TeX")
  end
  if !uses_math && front["katex"]
    warnings << Failure.new(name, "front matter sets katex: but the body has no $$ math; the post loads KaTeX for nothing")
  end

  if has_mermaid_fence && !front["mermaid"]
    failures << Failure.new(name, "body has a ```mermaid fence but front matter has no `mermaid: true`; it renders as a code block")
  end
  if !has_mermaid_fence && front["mermaid"]
    warnings << Failure.new(name, "front matter sets mermaid: but the body has no ```mermaid fence")
  end

  # Same contract for the interactive figures in assets/js/viz.js, which fail
  # soft in the same way: without the flag the script never loads and the fence
  # ships as a visible block of config.
  if has_viz_fence && !front["viz"]
    failures << Failure.new(name, "body has a ```viz fence but front matter has no `viz: true`; it renders as a code block")
  end
  if !has_viz_fence && front["viz"]
    warnings << Failure.new(name, "front matter sets viz: but the body has no ```viz fence")
  end

  # A `type:` viz.js does not know leaves the fence on the page untouched — the
  # renderer deliberately does not throw or blank it — so a typo is invisible
  # here and obvious to a reader. Keep this list in step with WIDGETS in
  # assets/js/viz.js.
  (viz_types - VIZ_TYPES).each do |t|
    failures << Failure.new(name, "```viz block has unknown type: #{t} (known: #{VIZ_TYPES.join(', ')})")
  end
  if has_viz_fence && viz_types.empty?
    failures << Failure.new(name, "```viz block has no `type:` line, so nothing is rendered")
  end

  # --- filenames become URLs ----------------------------------------------
  #
  # `2023-03-27-simple-convolution-neural-network-example copy.md` published at
  # /simple-convolution-neural-network-example-copy/ for two years.
  if name.match?(/\s/)
    warnings << Failure.new(name, "filename contains a space, which is slugified into the public URL")
  end
  if name.match?(/copy/i)
    failures << Failure.new(name, "filename contains 'copy'; it is baked into the public URL")
  end
end

# --- duplicate titles ------------------------------------------------------
#
# Three posts were titled "Strided Convolutions", two "EfficientNet" and two
# "Data Augmentation" — and two of those titles described a different article
# than the one under them. Listings, search, the feed and the series nav all show
# the title, so readers had no way to tell them apart.
titles.each do |title, files|
  next if files.length < 2

  failures << Failure.new(files.join(", "), "duplicate title #{title.inspect}")
end

# --- Portfolio Projects ----------------------------------------------------
#
# /work/ renders every Project in _data/portfolio/projects.yml on every language
# version of the page, and Liquid renders a missing field as nothing: a card with
# no Role, a blank kind tag, or a Service tag that is an empty pill. A Client
# reads that as carelessness. These are the fields every card shows, and the
# sets they must come from. Skipped when the tree has no Portfolio data, which is
# true of a fixture tree built for the post checks alone.
PORTFOLIO = File.join(ROOT, "_data", "portfolio")
portfolio_languages = nil
# Every Project id, and the Featured ones, for the Case study checks below.
# nil when the tree has no Portfolio data, so those checks are skipped too.
project_ids = nil
featured_ids = []
# Hidden Projects: on no Portfolio page, with every Case study unpublished.
hidden_ids = []
PROJECTS = File.join(PORTFOLIO, "projects.yml")
if File.exist?(PROJECTS)
  # A missing, malformed or wrongly shaped data file is reported, not raised: a
  # backtrace would end the run and hide every other result (see
  # split_front_matter). Shape matters as much as syntax. A projects.yml written
  # as a mapping would otherwise lint clean with no Projects checked at all, and
  # a services.yml written as a list would crash on `.keys`.
  load_data = lambda do |name, shape|
    where = "_data/portfolio/#{name}"
    path = File.join(PORTFOLIO, name)
    unless File.exist?(path)
      failures << Failure.new(where, "is missing; the Portfolio cannot render without it")
      return nil
    end
    data = YAML.safe_load_file(path, permitted_classes: [Date], aliases: true)
    return data if data.is_a?(shape)

    expected = shape == Array ? "a list" : "a mapping"
    failures << Failure.new(where, "must be #{expected} at the top level (found #{data.class.name.downcase})")
    nil
  rescue Psych::SyntaxError => e
    failures << Failure.new(where, "is not valid YAML: #{e.message}")
    nil
  end
  service_data = load_data.("services.yml", Hash) || {}
  kind_data = load_data.("kinds.yml", Hash) || {}
  services = service_data.keys
  kinds = kind_data.keys
  # English is the language every Project is written in first, so its `links:`
  # block is the authority on which link types exist.
  strings = load_data.("strings.yml", Hash)
  link_types = []
  if strings
    en_links = strings["en"].is_a?(Hash) ? strings["en"]["links"] : nil
    if en_links.is_a?(Hash)
      link_types = en_links.keys
    else
      failures << Failure.new("_data/portfolio/strings.yml", "has no `en: links:` mapping, so no link type is defined")
    end
  end

  # Every language the Portfolio is written in has every label. The languages
  # are the blocks of strings.yml; a block there is what makes a language
  # version renderable. Liquid prints a missing label as nothing, so a kind,
  # Service or link type added in English only would show as an empty tag, and a
  # UI string added in English only as an empty heading, on the other pages.
  portfolio_languages = strings ? strings.keys.map(&:to_s) : []
  strings_where = "_data/portfolio/strings.yml"
  # "links.code" for a nested key, so the message says which one is missing.
  key_paths = lambda do |hash, prefix = nil|
    hash.flat_map do |key, value|
      path = [prefix, key].compact.join(".")
      value.is_a?(Hash) ? key_paths.(value, path) : [path]
    end
  end
  reference = strings && strings["en"].is_a?(Hash) ? key_paths.(strings["en"]) : []
  portfolio_languages.each do |code|
    unless LOCALES.key?(code)
      failures << Failure.new(strings_where, "#{code} is not a language in _data/languages.yml")
      next
    end
    next if code == "en"

    block = strings[code].is_a?(Hash) ? strings[code] : {}
    reference.each do |path|
      value = block.dig(*path.split("."))
      failures << Failure.new(strings_where, "#{code} has no label for #{path}") if value.to_s.strip.empty?
    end
  end
  portfolio_languages.select { |code| LOCALES.key?(code) }.each do |code|
    kind_data.each do |kind, labels|
      label = labels.is_a?(Hash) ? labels[code] : nil
      failures << Failure.new("_data/portfolio/kinds.yml", "kind #{kind} has no #{code} label") if label.to_s.strip.empty?
    end
    service_data.each do |service, text|
      text = text.is_a?(Hash) && text[code].is_a?(Hash) ? text[code] : {}
      %w[name summary].each do |field|
        if text[field].to_s.strip.empty?
          failures << Failure.new("_data/portfolio/services.yml", "Service #{service} has no #{code} #{field}")
        end
      end
    end
  end
  projects = load_data.("projects.yml", Array) || []
  seen_ids = Hash.new(0)
  project_ids = projects.filter_map { |project| project["id"].to_s.strip if project.is_a?(Hash) }

  projects.each_with_index do |project, i|
    project = {} unless project.is_a?(Hash)
    id = project["id"].to_s.strip
    where = "_data/portfolio/projects.yml (#{id.empty? ? "Project ##{i + 1}" : id})"
    fail_with = ->(message) { failures << Failure.new(where, message) }

    # The id becomes the card's HTML id ("project-<id>") and a link target.
    if id.empty?
      fail_with.("has no id")
    else
      seen_ids[id] += 1
      fail_with.("id: #{id} must be lowercase letters, digits and hyphens") unless id.match?(/\A[a-z0-9]+(-[a-z0-9]+)*\z/)
    end

    %w[title role summary].each do |field|
      fail_with.("has no #{field}") if project[field].to_s.strip.empty?
    end

    kind = project["kind"].to_s.strip
    if kind.empty?
      fail_with.("has no kind (one of: #{kinds.join(', ')})")
    elsif !kinds.include?(kind)
      fail_with.("kind: #{kind} is not defined in _data/portfolio/kinds.yml")
    end

    # The date is what cards are to be ordered by. YAML reads 2026-12-13 as a
    # Date; anything else (a quoted string, "last spring") would sort as text or
    # not at all.
    date = project["date"]
    if date.nil?
      fail_with.("has no date")
    elsif !date.is_a?(Date)
      fail_with.("date: #{date} is not a date (write YYYY-MM-DD, unquoted)")
    end

    tagged = Array(project["services"])
    if tagged.empty?
      fail_with.("has no services (one or more of: #{services.join(', ')})")
    else
      (tagged.map(&:to_s) - services).each do |s|
        fail_with.("service: #{s} is not defined in _data/portfolio/services.yml")
      end
    end

    Array(project["links"]).each do |link|
      link = {} unless link.is_a?(Hash)
      type = link["type"].to_s
      unless link_types.include?(type)
        fail_with.("link type: #{type} is not defined under `links:` in _data/portfolio/strings.yml")
        next
      end
      fail_with.("has a #{type} link with no url") if link["url"].to_s.strip.empty?
    end

    # Visibility decides what a card may show. A typo ("privte") is the
    # dangerous case: the card would render as public, code link and all.
    visibility = project.fetch("visibility", "public").to_s
    unless VISIBILITIES.include?(visibility)
      fail_with.("visibility: #{visibility} is not one of #{VISIBILITIES.join(', ')}")
    end

    # A Private project's repository is private, so its code link is a 404 for
    # every Client who clicks it. The card offers a demo on request instead.
    if visibility == "private" && Array(project["links"]).any? { |l| l.is_a?(Hash) && l["type"] == "code" }
      fail_with.("Private project has a code link; a Client would get a 404 (offer a demo on request instead)")
    end

    # A Confidential project is under NDA: the card names only the sector and
    # region, and shows nothing that could identify the client. Any link (its
    # code, a demo, a merged pull request) or image could.
    if visibility == "confidential"
      fail_with.("Confidential project has links; it may show none") if project["links"] || project["contributions"]
      fail_with.("Confidential project has an image; it may show none") if project["image"]
      %w[sector region].each do |field|
        fail_with.("Confidential project has no #{field} (shown in place of the client)") if project[field].to_s.strip.empty?
      end
    end

    # A grouped open-source card lists each merged contribution by title and
    # link; either one missing renders an empty list item or a dead link.
    Array(project["contributions"]).each do |contribution|
      contribution = {} unless contribution.is_a?(Hash)
      %w[title url].each do |field|
        fail_with.("has a contribution with no #{field}") if contribution[field].to_s.strip.empty?
      end
    end

    # A Testimonial is a real quote from a real person: without an attribution
    # (a name, or an anonymised role) it reads as made up.
    if (testimonial = project["testimonial"])
      testimonial = {} unless testimonial.is_a?(Hash)
      fail_with.("Testimonial has no quote") if testimonial["quote"].to_s.strip.empty?
      fail_with.("Testimonial has no attribution (a name, or an anonymised role)") if testimonial["attribution"].to_s.strip.empty?
    end

    # Related posts are named by slug. One that matches no post renders nothing
    # at all (the card looks it up), so a typo or a renamed post would vanish
    # silently from every card that cites it.
    Array(project["related_posts"]).each do |slug|
      fail_with.("related post #{slug} is not a post in _posts") unless post_slugs.include?(slug.to_s)
    end

    # Translations: `translations: {vi: {role:, summary:, title:}}`. A key that
    # is not a defined language is never read by any page, so the text a Client
    # was meant to see silently falls back to English ("vn" for "vi").
    translations = project["translations"] || {}
    unless translations.is_a?(Hash)
      fail_with.("translations must be a mapping of language code to text")
      translations = {}
    end
    translations.each do |code, text|
      unless LOCALES.key?(code.to_s)
        fail_with.("translation #{code} is not a language in _data/languages.yml")
        next
      end
      # A card is translated whole or not at all (_includes/project-card.html),
      # so a translation without its Role or summary would show an empty field
      # instead of falling back to English with the notice.
      text = text.is_a?(Hash) ? text : {}
      %w[role summary].each do |field|
        fail_with.("translation #{code} has no #{field}") if text[field].to_s.strip.empty?
      end
    end

    # A Featured project leads every language version of the Portfolio and has
    # a Case study in each. Its card falling back to English on the vi and zh
    # pages would put the one untranslated card first, above the translated
    # Case study it links to.
    # `hidden: true` takes a Project off every Portfolio page and keeps its
    # data, so it comes back by deleting one line. Anything but a boolean
    # would be read by Liquid as hidden or not by accident.
    unless [nil, true, false].include?(project["hidden"])
      fail_with.("hidden: must be true or false (found #{project['hidden'].inspect})")
    end
    hidden_ids << id if project["hidden"] == true && !id.empty?

    # A hidden Project leads no page, so its Featured rules wait until it is
    # shown again (its Case studies are checked for being unpublished below).
    if project["featured"] == true && project["hidden"] != true
      featured_ids << id unless id.empty?
      (portfolio_languages - ["en"]).each do |code|
        fail_with.("Featured project has no #{code} translation") unless translations[code].is_a?(Hash)
      end
    end
  end

  seen_ids.each do |id, count|
    failures << Failure.new("_data/portfolio/projects.yml", "duplicate Project id #{id.inspect}") if count > 1
  end
end

# --- Portfolio pages and Case studies declare their language ---------------
#
# A Portfolio page or Case study renders in the language its `lang:` names, and
# nothing else says what language it is in. The site-wide default (_config.yml)
# gives every page `lang: en` and `locale: en_US`, so a Vietnamese page that
# forgot either would announce itself as English to screen readers or ship
# og:locale en_US to every link preview. Unlike posts, `lang:` is therefore
# required here.
PORTFOLIO_LAYOUTS = %w[portfolio case-study].freeze
# Case study pages by the Project they tell: { id => [[where, lang, ref, published], ...] }.
case_studies = Hash.new { |hash, key| hash[key] = [] }
Dir.glob(File.join(ROOT, "_pages", "**", "*.{md,markdown,html}")).sort.each do |path|
  front, = split_front_matter(File.read(path, encoding: "UTF-8"))
  next unless front.is_a?(Hash) && PORTFOLIO_LAYOUTS.include?(front["layout"])

  where = path.delete_prefix("#{ROOT}/")
  lang = front["lang"].to_s.strip

  # A Case study takes its Role, Services and links from its Project's data
  # (_layouts/case-study.html), so it must name one that exists; a typo would
  # render a Case study with no Role and no Services.
  if front["layout"] == "case-study"
    project = front["project"].to_s.strip
    if project.empty?
      failures << Failure.new(where, "a Case study needs project: (the id of a Project in _data/portfolio/projects.yml)")
    elsif project_ids && !project_ids.include?(project)
      failures << Failure.new(where, "project: #{project} is not a Project in _data/portfolio/projects.yml")
    else
      case_studies[project] << [where, lang, front["ref"].to_s.strip, front["published"] != false]
    end
  end

  if lang.empty?
    failures << Failure.new(where, "a Portfolio page needs lang: and locale: (one of: #{LOCALES.keys.join(', ')})")
    next
  end
  lang_locale_problems(front).each { |m| failures << Failure.new(where, m) }
  # Every word on the page comes from that language's block, so without one the
  # page renders as headings with nothing in them.
  if portfolio_languages && LOCALES.key?(lang) && !portfolio_languages.include?(lang)
    failures << Failure.new(where, "lang: #{lang} has no block in _data/portfolio/strings.yml")
  end
end

# --- every Featured project has a Case study in every language -------------
#
# The Featured card links to its Case study in the page's language. A missing
# one is a card with no link on one language's Portfolio, and the strongest
# evidence left half-translated. The language versions of one Case study are
# linked by a shared `ref:`; two refs split them into separate sets, each with
# a language switcher that is missing the others, and two pages in one language
# leave the card unable to say which is the Case study.
if project_ids
  featured_ids.each do |id|
    # Only a published Case study is one the card can link to.
    present = case_studies[id].select { |page| page[3] }.map { |_, lang, _| lang }
    (portfolio_languages - present).each do |code|
      failures << Failure.new("_data/portfolio/projects.yml (#{id})", "Featured project has no Case study in #{code} " \
                                                                       "(a page with layout: case-study, project: #{id}, lang: #{code})")
    end
  end
  # A Case study of a hidden Project would be a page no card links to, still
  # in the sitemap and the language switcher. Hiding keeps it as a draft.
  hidden_ids.each do |id|
    case_studies[id].each do |where, _, _, published|
      next unless published

      failures << Failure.new(where, "Case study of #{id} is published, but the Project is hidden " \
                                     "(add published: false, or remove hidden: from the Project)")
    end
  end
  case_studies.each do |id, pages|
    refs = pages.map { |_, _, ref| ref }.uniq
    if refs.include?("") || refs.size > 1
      failures << Failure.new(pages.map(&:first).join(", "),
                              "Case studies of #{id} do not share one ref: (found #{refs.map(&:inspect).join(', ')})")
    end
    pages.group_by { |_, lang, _| lang }.each do |lang, same|
      next if same.size < 2

      failures << Failure.new(same.map(&:first).join(", "), "Case studies of #{id}: more than one in #{lang}")
    end
  end
end

# --- Chinese is Traditional Chinese, as written in Taiwan ------------------
#
# The Portfolio's Chinese version is for Clients in Taiwan (zh-TW), and Claude
# drafts it. A Simplified character in a draft reads as careless, or as written
# for somebody else. These are common characters that exist only in Simplified
# Chinese: each was checked with OpenCC to have a different Traditional form,
# so none of them is ever correct in zh-TW text. Not exhaustive; it catches the
# accidental Simplified draft, not a single rare character. Vocabulary (a
# mainland word written in Traditional characters) is beyond a character list
# and is left to review.
TRADITIONAL_LANGS = %w[zh-TW].freeze
SIMPLIFIED_ONLY = "与专业东两个为么习书产从仓们优会传体侦储关写准别务动区协单历双发号响图块处复头学实审对将层帮库应开归录态战户执扩护报择据数无时显机杂权来构标样档检毁没测满点状献环现电监码确种稳签简类级线练组经结给络统绩续维缓编网脑节营观视览计认让训议讯记许设证试误说请读调负贡账质资车软载辑输过运还这进连选递钟销错镜长门问间队阶页项预频题验".chars.to_set.freeze

simplified_in = ->(text) { text.to_s.chars.select { |c| SIMPLIFIED_ONLY.include?(c) }.uniq }
report_simplified = lambda do |where, text|
  found = simplified_in.(text)
  next if found.empty?

  failures << Failure.new(where, "zh-TW text has Simplified Chinese #{found.join(' ')}; write it in Traditional characters")
end

# Every value under a zh-TW key in the Portfolio data.
zh_values = lambda do |node, path, inside, &block|
  case node
  when Hash then node.each { |k, v| zh_values.(v, path + [k.to_s], inside || TRADITIONAL_LANGS.include?(k.to_s), &block) }
  when Array then node.each_with_index { |v, i| zh_values.(v, path + [i.to_s], inside, &block) }
  when String then block.call(path.join("."), node) if inside
  end
end
%w[kinds services strings projects].each do |name|
  path = File.join(ROOT, "_data", "portfolio", "#{name}.yml")
  next unless File.exist?(path)

  data = begin
    YAML.safe_load_file(path, permitted_classes: [Date], aliases: true)
  rescue Psych::SyntaxError
    next # already reported by the Project checks above
  end
  zh_values.(data, [], false) { |key, text| report_simplified.("_data/portfolio/#{name}.yml (#{key})", text) }
end

# Every page, post or other, that declares a Traditional Chinese lang:.
Dir.glob(File.join(ROOT, "{_pages,_posts}", "**", "*.{md,markdown,html}")).sort.each do |path|
  raw = File.read(path, encoding: "UTF-8")
  front, = split_front_matter(raw)
  next unless front.is_a?(Hash) && TRADITIONAL_LANGS.include?(front["lang"].to_s.strip)

  report_simplified.(path.delete_prefix("#{ROOT}/"), raw)
end

# --- report ----------------------------------------------------------------
warnings.each { |w| puts "warning: #{w.file}: #{w.message}" }

if failures.empty?
  puts "content lint: #{posts.length} posts OK#{warnings.empty? ? '' : " (#{warnings.length} warnings)"}"
  exit 0
end

puts
failures.each { |f| puts "error: #{f.file}: #{f.message}" }
puts
puts "content lint: #{failures.length} error#{'s' if failures.length != 1} across #{posts.length} posts"
exit 1
