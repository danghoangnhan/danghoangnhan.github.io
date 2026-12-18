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
# 3. The same build uses script/fixtures/portfolio/projects.yml for its
#    Projects: one card per visibility and optional element. /work/ must order
#    them, withhold what Private and Confidential cards may not show, and render
#    Testimonials, Related posts and grouped contributions.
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
reject private-code-link "Private project card project-secret renders a code link"
reject confidential-link "Confidential project card project-nda renders a link off this site"
reject confidential-image "Confidential project card project-nda renders an image"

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
cp "$repo"/script/fixtures/portfolio/projects.yml "$work/src/_data/portfolio/projects.yml"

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
  --expect-unlinked /about | tee "$work/out"
echo "ok"

# 3. Project cards, built from script/fixtures/portfolio/projects.yml.
work_page="$work/site/work/index.html"
fail() { echo "FAIL: $1" >&2; exit 1; }
# The HTML of one card, by Project id.
card() { ruby -e 'print File.read(ARGV[0])[%r{<article\b[^>]*id="project-#{ARGV[1]}".*?</article>}m].to_s' "$work_page" "$1"; }

echo "== the checker saw the Private and Confidential cards, and neither leaked"
grep -q "Project cards 4 public, 1 private, 1 confidential, none leaking" "$work/out" \
  || fail "expected 4 public, 1 private and 1 confidential card"
echo "ok"

echo "== cards are ordered Featured first, then newest first"
order="$(grep -o 'id="project-[a-z0-9-]*"' "$work_page" | sed 's/id="project-//; s/"//' | tr '\n' ' ')"
[ "$order" = "fixture-featured fixture-extras fixture-private fixture-confidential fixture-grouped fixture-old " ] \
  || fail "card order is: $order"
echo "ok"

echo "== a Private card offers a demo on request instead of its code"
private="$(card fixture-private)"
grep -qF 'https://example.test/private-demo' <<<"$private" || fail "Private card lost its demo link"
grep -qF 'https://example.test/private-code' <<<"$private" && fail "Private card renders its code link"
grep -qF 'href="#portfolio-cta-heading"' <<<"$private" || fail "Private card has no on-request note pointing at the Inquiry call to action"
echo "ok"

echo "== a Confidential card shows sector and region, and nothing that leaks"
confidential="$(card fixture-confidential)"
grep -qF 'Logistics, Taiwan' <<<"$confidential" || fail "Confidential card does not show sector and region"
grep -q 'example.test\|<img' <<<"$confidential" && fail "Confidential card renders a link or image"
echo "ok"

echo "== a Testimonial renders verbatim with its attribution; a Related post links to the post"
extras="$(card fixture-extras)"
grep -qF 'Daniel’s pipeline ran the first week &amp; never stopped.' <<<"$extras" || fail "Testimonial is not verbatim"
grep -qF 'Operations lead, fixture company' <<<"$extras" || fail "Testimonial has no attribution"
grep -qF '<a href="/fixture-post-en/">Fixture post</a>' <<<"$extras" || fail "Related post is not a link to the post"
echo "ok"

echo "== a grouped card renders each merged contribution"
grouped="$(card fixture-grouped)"
for n in 1 2 3; do
  grep -qF "href=\"https://example.test/pr/$n\"" <<<"$grouped" || fail "grouped card lacks contribution $n"
done
echo "ok"
