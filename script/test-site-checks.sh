#!/usr/bin/env bash
#
# Tests for the built-site checks in script/check-site.rb.
#
# 1. The checker must FAIL on hand-made broken builds in script/fixtures/site-check:
#    hreflang that is not reciprocal, a language listed twice, an og:locale that
#    contradicts <html lang>, mismarked English-fallback Project cards, and a
#    Work menu label in the wrong language. It must also
#    report, not crash on, an --expect path with a malformed escape. A check nobody
#    has ever seen fail is not a guardrail.
# 2. The real templates are built over a copy of this repo with the fixtures in
#    script/fixtures/translated-pages added: three pages sharing one `ref:`, a
#    page whose `ref:` has no sibling, and two posts sharing a `ref:`; and with
#    one Project translated into Vietnamese and one fixture Project in English
#    only. The checker must pass, and must find links exactly where the fixtures
#    say they belong, on the three Portfolio pages too.
#
# The fixtures are copied into a scratch tree rather than living in _pages/ and
# _posts/, so they never reach the published site.
#
# Needs the bundle (`bundle install`); run from anywhere.

set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
check="$repo/script/check-site.rb"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Each broken fixture build, and the error the checker must give for it.
reject() {
  local fixture="$1" message="$2"
  echo "== checker rejects $fixture"
  if SITE_CHECK_ROOT="$repo/script/fixtures/site-check/$fixture" ruby "$check" 2>"$work/out"; then
    echo "FAIL: check-site.rb passed $fixture" >&2
    exit 1
  fi
  grep -q "$message" "$work/out" || { cat "$work/out" >&2; echo "FAIL: wrong error for $fixture" >&2; exit 1; }
  echo "ok"
}
reject non-reciprocal "not reciprocal"
reject duplicate-language "appears more than once"
reject wrong-locale "og:locale en_US does not match <html lang=\"vi\">, expected vi_VN"
# Project cards on a translated Portfolio page, compared with the English page:
# English text must be marked lang="en" and carry the localised notice, and a
# translated card must carry neither. The fixture's ok-* cards are both correct.
reject card-fallback 'card unmarked shows English text without the "shown in English" notice'
reject card-fallback 'card unlabelled has the "shown in English" notice, but its text is not marked lang="en"'
reject card-fallback 'card mistranslated has the "shown in English" notice, but shows a translation'
reject card-fallback 'card wrong-notice: the notice reads "Shown in English.", expected "Dự án này hiện chỉ có bản tiếng Anh."'
# The Work menu item is localised on Portfolio pages and English everywhere else.
reject nav-label '/vi/work/: the Work menu item reads "Work", expected "Dự án"'
reject nav-label '/vi/post/: the Work menu item reads "Dự án", expected "Work"'

# A malformed percent-escape in an --expect path is reported as missing, not
# raised as an ArgumentError. (An href with one never gets this far: the parse
# step already reports it as malformed.)
echo "== checker reports a malformed --expect path"
if SITE_CHECK_ROOT="$repo/script/fixtures/site-check/non-reciprocal" ruby "$check" --expect-linked /50%zz/ 2>"$work/out"; then
  echo "FAIL: check-site.rb passed a malformed --expect path" >&2
  exit 1
fi
grep -q "/50%zz/: expected in the build, but it is missing" "$work/out" || { cat "$work/out" >&2; echo "FAIL: wrong error for a malformed --expect path" >&2; exit 1; }
echo "ok"

echo "== templates link translated pages and posts"
mkdir "$work/src"
tar -C "$repo" \
  --exclude=./.git --exclude=./_site --exclude=./.scratch --exclude=./.jekyll-cache \
  --exclude=./vendor --exclude=./.bundle --exclude=./node_modules \
  -cf - . | tar -C "$work/src" -xf -
cp "$repo"/script/fixtures/translated-pages/_pages/*.md "$work/src/_pages/"
cp "$repo"/script/fixtures/translated-pages/_posts/*.md "$work/src/_posts/"

# The Portfolio with one translated Project and one in English only: the first
# real Project gains a Vietnamese translation, and a fixture Project with none is
# appended. The checker compares every card with the English page; the greps
# below make sure both kinds of card were actually there to compare.
ruby -ryaml -rdate -e '
  f = ARGV[0]
  projects = YAML.safe_load_file(f, permitted_classes: [Date], aliases: true)
  projects.first["translations"] = { "vi" => { "role" => "FIXTURE vai trò", "summary" => "FIXTURE bản dịch tiếng Việt." } }
  projects << { "id" => "fixture-untranslated", "title" => "Fixture", "kind" => "own", "role" => "Author",
                "summary" => "A fixture Project with no translation.", "date" => Date.new(2000, 1, 1),
                "services" => [projects.first["services"].first] }
  File.write(f, projects.to_yaml)
' "$work/src/_data/portfolio/projects.yml"

# Built from $repo so bundler finds its own Gemfile and installed gems.
(cd "$repo" && JEKYLL_ENV=production bundle exec jekyll build --quiet \
  --source "$work/src" --destination "$work/site")

SITE_CHECK_ROOT="$work/site" ruby "$check" \
  --expect-linked /fixture/pair/ \
  --expect-linked /vi/fixture/pair/ \
  --expect-linked /zh/fixture/pair/ \
  --expect-linked /fixture-post-en/ \
  --expect-linked /fixture-post-vi/ \
  --expect-linked /work/ \
  --expect-linked /vi/work/ \
  --expect-linked /zh/work/ \
  --expect-unlinked /fixture/lone/ \
  --expect-unlinked /about
echo "ok"

echo "== Portfolio cards fall back to English per Project"
notices() { grep -o 'class="project-card__fallback"' "$work/site/$1/index.html" | wc -l | tr -d ' '; }
vi="$work/site/vi/work/index.html"
grep -q "FIXTURE bản dịch tiếng Việt." "$vi" || { echo "FAIL: /vi/work/ does not show the Vietnamese translation" >&2; exit 1; }
[ "$(notices vi/work)" = 1 ] || { echo "FAIL: /vi/work/ has $(notices vi/work) notices, expected 1 (the untranslated Project)" >&2; exit 1; }
[ "$(notices zh/work)" = 2 ] || { echo "FAIL: /zh/work/ has $(notices zh/work) notices, expected 2 (no Project is in Chinese)" >&2; exit 1; }
[ "$(notices work)" = 0 ] || { echo "FAIL: /work/ shows the English-fallback notice" >&2; exit 1; }
echo "ok"
