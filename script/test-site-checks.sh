#!/usr/bin/env bash
#
# Tests for the built-site checks in script/check-site.rb.
#
# 1. The checker must FAIL on hand-made broken builds in script/fixtures/site-check:
#    hreflang that is not reciprocal, and a language listed twice. It must also
#    report, not crash on, an --expect path with a malformed escape. A check nobody
#    has ever seen fail is not a guardrail.
# 2. The real templates are built over a copy of this repo with the fixtures in
#    script/fixtures/translated-pages added: three pages sharing one `ref:`, a
#    page whose `ref:` has no sibling, and two posts sharing a `ref:`. The checker
#    must pass, and must find links exactly where the fixtures say they belong.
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

# Built from $repo so bundler finds its own Gemfile and installed gems.
(cd "$repo" && JEKYLL_ENV=production bundle exec jekyll build --quiet \
  --source "$work/src" --destination "$work/site")

SITE_CHECK_ROOT="$work/site" ruby "$check" \
  --expect-linked /fixture/pair/ \
  --expect-linked /vi/fixture/pair/ \
  --expect-linked /zh/fixture/pair/ \
  --expect-linked /fixture-post-en/ \
  --expect-linked /fixture-post-vi/ \
  --expect-unlinked /fixture/lone/ \
  --expect-unlinked /about
echo "ok"
