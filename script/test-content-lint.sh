#!/usr/bin/env bash
#
# Tests for script/lint-content.rb, by the CONTENT_LINT_ROOT override.
#
# The base tree is script/fixtures/content-lint/base (one valid post) plus this
# repo's real _posts/ and _data/, so the Project data that ships is the data under test and
# must lint clean. Each case then breaks exactly one thing in a copy of that tree
# and asserts the linter fails with the expected message. A check nobody has ever
# seen fail is not a guardrail.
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
