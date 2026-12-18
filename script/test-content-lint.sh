#!/usr/bin/env bash
#
# Tests for script/lint-content.rb, by the CONTENT_LINT_ROOT override.
#
# The base tree is script/fixtures/content-lint/base (one valid post) plus this
# repo's real _posts/, _data/ and _pages/, so the Project data and Portfolio
# pages that ship are the data under test and must lint clean. Each case then
# breaks exactly one thing in a copy of that tree and asserts the linter fails
# with the expected message. A check nobody has ever seen fail is not a
# guardrail.
#
# Cases mutate _data/portfolio/projects.yml with a line of Ruby, applied to the
# first Project (`p`) or the whole list (`ps`). Needs only ruby.

set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
lint="$repo/script/lint-content.rb"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failed=0

base() {
  rm -rf "$work/tree"
  mkdir -p "$work/tree"
  cp -R "$repo/script/fixtures/content-lint/base/." "$work/tree/"
  cp -R "$repo/_data" "$work/tree/_data"
  cp -R "$repo/_pages" "$work/tree/_pages"
  # The real posts too, so Related posts in the real Project data resolve, and
  # the assets they name as images (linked: they are only read).
  cp "$repo"/_posts/* "$work/tree/_posts/"
  ln -s "$repo/assets" "$work/tree/assets"
}

# mutate RUBY: run RUBY with `ps` (all Projects) and `p` (the first) bound.
mutate() {
  ruby -ryaml -rdate -e '
    f = ARGV[0]
    ps = YAML.safe_load_file(f, permitted_classes: [Date], aliases: true)
    p = ps.first
    eval(ARGV[1])
    File.write(f, ps.to_yaml)
  ' "$work/tree/_data/portfolio/projects.yml" "$1"
}

expect_pass() {
  if CONTENT_LINT_ROOT="$work/tree" ruby "$lint" >"$work/out" 2>&1; then
    echo "ok   $1"
  else
    echo "FAIL $1: lint failed on a valid tree"; cat "$work/out"; failed=1
  fi
}

expect_fail() {
  local name="$1" message="$2"
  if CONTENT_LINT_ROOT="$work/tree" ruby "$lint" >"$work/out" 2>&1; then
    echo "FAIL $name: lint passed"; failed=1
  elif grep -qF -- "$message" "$work/out"; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected \"$message\""; cat "$work/out"; failed=1
  fi
}

break_one() { # name, ruby mutation, expected message
  base
  mutate "$2"
  expect_fail "$1" "$3"
}

base
expect_pass "real Project data is valid"

break_one "Project without a kind"      'p.delete("kind")'              "has no kind"
break_one "Project with undefined kind" 'p["kind"] = "hobby"'           "kind: hobby is not defined"
break_one "Project without a title"     'p["title"] = ""'                "has no title"
break_one "Project without a Role"      'p["role"] = " "'               "has no role"
break_one "Project without a summary"   'p.delete("summary")'           "has no summary"
break_one "Project without a date"      'p.delete("date")'              "has no date"
break_one "Project with a bad date"     'p["date"] = "last spring"'     "date: last spring is not a date"
break_one "Project without a Service"   'p["services"] = []'            "has no services"
break_one "Project with undefined Service" 'p["services"] = ["juggling"]' "service: juggling is not defined"
break_one "Project without an id"       'p.delete("id")'                "has no id"
break_one "id that is not URL-safe"     'p["id"] = "Sahi RS"'           "must be lowercase letters"
break_one "duplicate Project id"        'ps << Marshal.load(Marshal.dump(p))'                   "duplicate Project id"
break_one "link with undefined type"    'p["links"] = [{"type" => "fax", "url" => "https://example.test/"}]' "link type: fax is not defined"
break_one "link without a url"          'p["links"] = [{"type" => "code"}]' "has a code link with no url"
break_one "translation in an undefined language" 'p["translations"] = {"fr" => {"role" => "Auteur", "summary" => "Un résumé."}}' "translation fr is not a language in _data/languages.yml"
break_one "translation without a summary" 'p["translations"] = {"vi" => {"role" => "Tác giả"}}' "translation vi has no summary"
break_one "translations as a list"       'p["translations"] = [{"vi" => {"role" => "Tác giả", "summary" => "Tóm tắt."}}]' "translations must be a mapping"

# Portfolio pages: the front matter of a real page, edited with sed.
break_page() { # name, page file, sed expression, expected message
  base
  sed -i "$3" "$work/tree/_pages/$2"
  expect_fail "$1" "$4"
}
break_page "Portfolio page whose locale does not match its lang" work-vi.md 's/^locale: .*/locale: zh_TW/' "lang: vi requires locale: vi_VN (found zh_TW)"
break_page "Portfolio page without a locale" work-zh.md '/^locale:/d' "lang: zh-TW requires locale: zh_TW (found nothing)"
break_page "Portfolio page without a lang" work.md '/^lang:/d' "a Portfolio page needs lang: and locale:"
break_page "Portfolio page in an undefined language" work-vi.md 's/^lang: .*/lang: fr/' "lang: fr is not a key in _data/languages.yml"

# Every language in strings.yml has every label: a kind, a Service or a link
# type without one renders as an empty tag on that language's page.
# break_data FILE RUBY: run RUBY with `d` bound to _data/portfolio/FILE.
break_data() { # name, file, ruby mutation, expected message
  base
  ruby -ryaml -rdate -e '
    f = ARGV[0]
    d = YAML.safe_load_file(f, permitted_classes: [Date], aliases: true)
    eval(ARGV[1])
    File.write(f, d.to_yaml)
  ' "$work/tree/_data/portfolio/$2" "$3"
  expect_fail "$1" "$4"
}
# The Chinese version is Traditional Chinese for Taiwan: a Simplified character
# slipping into a draft is caught in data and in page text alike.
break_data "Simplified character in zh-TW data" strings.yml 'd["zh-TW"]["intro"] = "我是这个平台的作者。"' "zh-TW text has Simplified Chinese 这"
break_page "Simplified character in a zh-TW page" work/archagent-zh.md 's/程式碼/程序代码/' "zh-TW text has Simplified Chinese 码"
break_data "kind without a vi label"     kinds.yml    'd["research"].delete("vi")'                 "kind research has no vi label"
break_data "Service without a zh name"   services.yml 'd["edge-ai"]["zh-TW"].delete("name")'          "Service edge-ai has no zh-TW name"
break_data "Service without a vi block"  services.yml 'd["llm-rag"].delete("vi")'                  "Service llm-rag has no vi name"
break_data "link type without a zh label" strings.yml 'd["zh-TW"]["links"].delete("pr")'              "zh-TW has no label for links.pr"
break_data "UI string missing in vi"     strings.yml  'd["vi"].delete("fallback_notice")'          "vi has no label for fallback_notice"
break_data "strings.yml in an undefined language" strings.yml 'd["fr"] = d["en"]'                 "strings.yml: fr is not a language in _data/languages.yml"
break_data "Portfolio page with no strings.yml block" strings.yml 'd.delete("vi")' "lang: vi has no block in _data/portfolio/strings.yml"

# Visibility: what a Private or Confidential project may not show.
break_one "undefined visibility"        'p["visibility"] = "secret"'    "visibility: secret is not one of"
break_one "Private project with a code link" 'p["visibility"] = "private"' "Private project has a code link"
break_one "Confidential project with a link" 'p["visibility"] = "confidential"; p["sector"] = "Logistics"; p["region"] = "Taiwan"' "Confidential project has links"
break_one "Confidential project with an image" 'p["visibility"] = "confidential"; p["sector"] = "Logistics"; p["region"] = "Taiwan"; p.delete("links"); p["image"] = {"src" => "/assets/images/x.png", "alt" => "x"}' "Confidential project has an image"
break_one "Confidential project with contributions" 'p["visibility"] = "confidential"; p["sector"] = "Logistics"; p["region"] = "Taiwan"; p.delete("links"); p["contributions"] = [{"title" => "Fix", "url" => "https://example.test/pr/1"}]' "Confidential project has links"
break_one "Confidential project without a sector" 'p["visibility"] = "confidential"; p.delete("links"); p["region"] = "Taiwan"' "Confidential project has no sector"
break_one "Confidential project without a region" 'p["visibility"] = "confidential"; p.delete("links"); p["sector"] = "Logistics"' "Confidential project has no region"

# Card extras.
base
mutate 'p["related_posts"] = ["fixture"]; p["testimonial"] = {"quote" => "Q.", "attribution" => "A"}'
expect_pass "Related post that exists, attributed Testimonial"
break_one "Testimonial without attribution" 'p["testimonial"] = {"quote" => "Great work."}' "Testimonial has no attribution"
break_one "Testimonial without a quote" 'p["testimonial"] = {"attribution" => "CTO, logistics start-up"}' "Testimonial has no quote"
break_one "Related post that does not exist" 'p["related_posts"] = ["no-such-post"]' "related post no-such-post is not a post in _posts"
break_one "contribution without a url" 'p["contributions"] = [{"title" => "Fix a typo"}]' "has a contribution with no url"
break_one "contribution without a title" 'p["contributions"] = [{"url" => "https://example.test/pr/1"}]' "has a contribution with no title"

# Case studies. A Featured project is the strongest evidence on the Portfolio,
# so it must have a Case study in every Portfolio language and a translated
# card. The fixture Project is a copy of the first real one, made Featured and
# translated; script/fixtures/content-lint/case-study holds its three pages.
featured_fixture='ps << Marshal.load(Marshal.dump(p)).merge("id" => "fixture-featured", "featured" => true,
  "translations" => {"vi" => {"role" => "Tác giả", "summary" => "Tóm tắt."}, "zh-TW" => {"role" => "作者", "summary" => "摘要。"}})'
case_studies="$repo/script/fixtures/content-lint/case-study"
featured() { # with the Case study pages named by the arguments (en vi zh)
  base
  mutate "$featured_fixture"
  local code
  for code in "$@"; do
    if [ "$code" = en ]; then cp "$case_studies/fixture-featured.md" "$work/tree/_pages/"
    else cp "$case_studies/fixture-featured-$code.md" "$work/tree/_pages/"; fi
  done
}
featured en vi zh
expect_pass "Featured project with a Case study in en, vi and zh"
featured en vi
expect_fail "Featured project without a zh Case study" "(fixture-featured): Featured project has no Case study in zh-TW"
featured
expect_fail "Featured project without any Case study" "(fixture-featured): Featured project has no Case study in en"
featured en vi zh
mutate 'ps.last["translations"].delete("zh-TW")'
expect_fail "Featured project without a zh card translation" "(fixture-featured): Featured project has no zh-TW translation"
featured en vi zh
sed -i 's/^project: .*/project: no-such-project/' "$work/tree/_pages/fixture-featured-vi.md"
expect_fail "Case study of an undefined Project" "project: no-such-project is not a Project in _data/portfolio/projects.yml"
featured en vi zh
sed -i '/^project:/d' "$work/tree/_pages/fixture-featured-zh.md"
expect_fail "Case study without a project" "a Case study needs project:"
featured en vi zh
sed -i 's/^ref: .*/ref: something-else/' "$work/tree/_pages/fixture-featured-zh.md"
expect_fail "Case studies of one Project with different refs" "Case studies of fixture-featured do not share one ref:"
featured en vi zh
sed -i 's/^locale: .*/locale: en_US/' "$work/tree/_pages/fixture-featured-vi.md"
expect_fail "Case study whose locale does not match its lang" "fixture-featured-vi.md: lang: vi requires locale: vi_VN (found en_US)"
featured en vi zh
cp "$case_studies/fixture-featured-vi.md" "$work/tree/_pages/fixture-featured-vi-copy.md"
expect_fail "two vi Case studies of one Project" "Case studies of fixture-featured: more than one in vi"

# Hiding a Project takes it off the site and keeps its drafts: `hidden: true` on
# the Project, `published: false` on each of its Case studies. A published Case
# study of a hidden Project is a page no card links to; an unpublished one of a
# visible Featured project is a card with no Case study.
unpublish() { sed -i '1a published: false' "$@"; }
featured en vi zh
mutate 'ps.last["hidden"] = true'
unpublish "$work/tree/_pages"/fixture-featured*.md
expect_pass "hidden Featured project whose Case studies are unpublished"
featured en vi zh
mutate 'ps.last["hidden"] = true'
unpublish "$work/tree/_pages"/fixture-featured.md "$work/tree/_pages"/fixture-featured-vi.md
expect_fail "hidden Project with a published Case study" "fixture-featured-zh.md: Case study of fixture-featured is published, but the Project is hidden"
featured en vi zh
unpublish "$work/tree/_pages"/fixture-featured-zh.md
expect_fail "Featured project whose zh Case study is unpublished" "(fixture-featured): Featured project has no Case study in zh-TW"
break_one "hidden that is not a boolean" 'p["hidden"] = "yes"' "hidden: must be true or false"

# Broken data files are reported, not raised.
base
printf 'own: [unclosed\n' > "$work/tree/_data/portfolio/kinds.yml"
expect_fail "malformed kinds.yml" "kinds.yml: is not valid YAML"
base
rm "$work/tree/_data/portfolio/services.yml"
expect_fail "missing services.yml" "services.yml: is missing"
base
printf 'sahi-rs:\n  title: sahi.rs\n' > "$work/tree/_data/portfolio/projects.yml"
expect_fail "projects.yml as a mapping" "projects.yml: must be a list"
base
printf -- '- computer-vision\n' > "$work/tree/_data/portfolio/services.yml"
expect_fail "services.yml as a list" "services.yml: must be a mapping"
base
printf 'en: Welcome\n' > "$work/tree/_data/portfolio/strings.yml"
expect_fail "strings.yml without en.links" "has no \`en: links:\` mapping"

exit "$failed"
