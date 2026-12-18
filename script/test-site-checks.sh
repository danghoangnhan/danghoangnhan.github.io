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
#    page whose `ref:` has no sibling, and two posts sharing a `ref:`. The checker
#    must pass, and must find links exactly where the fixtures say they belong.
# 3. The same build uses script/fixtures/portfolio/projects.yml for its
#    Projects: one card per visibility and optional element. /work/ must order
#    them, withhold what Private and Confidential cards may not show, and render
#    Testimonials, Related posts and grouped contributions, mark English data
#    lang="en" on the translated pages, and link each Service to its Projects.
#    The scratch tree's resume_url also loses its trailing slash, which
#    _includes/resume.html must restore.
#    One of them is translated into Vietnamese; the rest must fall back to
#    English on /vi/work/ and /zh/work/, marked as such.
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
reject private-code-link "Private project card project-secret renders a code link"
reject confidential-link "Confidential project card project-nda renders a link off this site"
# A protocol-relative href (//host/) starts with "/" but leaves the site.
reject confidential-link "Confidential project card project-protocol-relative renders a link off this site"
reject confidential-image "Confidential project card project-nda renders an image"
# Case studies: each links back to the Portfolio in its own language and ends
# with the call to action, and a card's Case study link stays in the card's
# language. The fixture's ok pages and ok card are correct.
reject case-study '/vi/work/wrong-back/: the link back to the Portfolio points at /work/, which is in en, not vi'
reject case-study '/vi/work/no-back/: Case study has no link back to the Portfolio'
reject case-study '/vi/work/no-cta/: Case study has no call to action'
reject case-study '/vi/work/: card wrong-lang links to the Case study /work/ok/, which is in en, not vi'
reject case-study '/vi/work/: card missing links to the Case study /vi/work/missing/, which is not in the build'
reject case-study '/vi/work/nav/: the Work menu item reads "Work", expected "Dự án"'
reject case-study '/vi/work/not-portfolio/: the link back to the Portfolio points at /vi/work/ok/, which is not a Portfolio page'
reject case-study '/vi/work/: card not-study links to the Case study /vi/work/, which is not a Case study'
if grep -q -e '/work/ok/:' -e 'card ok ' "$work/out"; then
  cat "$work/out" >&2; echo "FAIL: the checker rejects a correct Case study or card" >&2; exit 1
fi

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
# The real Case studies tell real Projects, which the fixture Projects replace;
# the fixture Case studies (copied above) tell fixture-featured and
# fixture-private instead.
rm -rf "$work/src/_pages/work"
# resume_url without its trailing slash: _includes/resume.html must add it back
# before appending resume.pdf, or every résumé link 404s.
sed -i 's|^resume_url: "\(.*\)/"$|resume_url: "\1"|' "$work/src/_config.yml"
grep -q '^resume_url: ".*[^/]"$' "$work/src/_config.yml" || { echo "FAIL: could not strip the slash from resume_url" >&2; exit 1; }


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
  --expect-linked /work/fixture-featured/ \
  --expect-linked /vi/work/fixture-featured/ \
  --expect-linked /zh/work/fixture-featured/ \
  --expect-unlinked /work/fixture-private/ \
  --expect-unlinked /fixture/lone/ \
  --expect-unlinked /about | tee "$work/out"
echo "ok"

# 3. Project cards, built from script/fixtures/portfolio/projects.yml.
work_page="$work/site/work/index.html"
fail() { echo "FAIL: $1" >&2; exit 1; }
# The HTML of one card, by Project id.
card() { ruby -e 'print File.read(ARGV[0])[%r{<article\b[^>]*id="project-#{ARGV[1]}".*?</article>}m].to_s' "$work_page" "$1"; }

echo "== the checker saw the Private and Confidential cards, and neither leaked"
# Counted over /work/, /vi/work/ and /zh/work/: each fixture card three times.
grep -q "Project cards 12 public, 3 private, 3 confidential, none leaking" "$work/out" \
  || fail "expected 4 public, 1 private and 1 confidential card on each of the three Portfolio pages"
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
# Not even by title: the lint rejects contributions on a Confidential project,
# and a pull request's title can name the client as surely as its link.
grep -qF 'NDA pull request' <<<"$confidential" && fail "Confidential card renders its contributions"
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

echo "== English text on a translated Portfolio page is marked lang=\"en\""
# Contribution and Related-post titles are English data on every page; a
# screen reader on /vi/work/ must be told so. On /work/ they need no mark.
vi_card() { ruby -e 'print File.read(ARGV[0])[%r{<article\b[^>]*id="project-#{ARGV[1]}".*?</article>}m].to_s' "$work/site/vi/work/index.html" "$1"; }
grep -qE '<a [^>]*lang="en"[^>]*>First contribution</a>' <<<"$(vi_card fixture-grouped)" \
  || fail "a contribution title on /vi/work/ is not marked lang=\"en\""
grep -qE '<a [^>]*lang="en"[^>]*>Fixture post</a>' <<<"$(vi_card fixture-extras)" \
  || fail "a Related-post title on /vi/work/ is not marked lang=\"en\""
grep -qE '<figure [^>]*lang="en"' <<<"$(vi_card fixture-extras)" \
  || fail "a Testimonial on /vi/work/ is not marked lang=\"en\""
grep -q 'lang="en"' <<<"$(card fixture-grouped)$(card fixture-extras)" \
  && fail "/work/ marks English text as lang=\"en\" (the page already is)"
echo "ok"

echo "== a hidden Project has no card, and its unpublished Case study no page"
# fixture-hidden is Featured and the newest, so unfiltered it would lead every
# Portfolio page and the llm-rag Service list (checked by the order above and
# the Service lists below); here, nothing names it at all.
for prefix in "" /vi /zh; do
  ! grep -q 'fixture-hidden' "$work/site$prefix/work/index.html" || fail "$prefix/work/ names the hidden Project"
done
[ ! -e "$work/site/work/fixture-hidden" ] || fail "the unpublished Case study of the hidden Project was built"
echo "ok"

echo "== each Service links the Projects tagged with it"
# From script/fixtures/portfolio/projects.yml: the card anchors each Service
# lists on every language's Portfolio page, in card order.
for prefix in "" /vi /zh; do
  page="$work/site$prefix/work/index.html"
  for expected in \
    "computer-vision:fixture-extras fixture-grouped fixture-old" \
    "llm-rag:fixture-featured fixture-private" \
    "data-pipelines:fixture-confidential" \
    "edge-ai:"; do
    service="${expected%%:*}"
    found="$(ruby -e 'item = File.read(ARGV[0])[%r{<li\b[^>]*data-service="#{ARGV[1]}".*?</li>}m].to_s
                      print item.scan(/href="#project-([a-z0-9-]+)"/).flatten.join(" ")' "$page" "$service")"
    [ "$found" = "${expected#*:}" ] || fail "$prefix/work/: Service $service links [$found], expected [${expected#*:}]"
  done
done
echo "ok"

echo "== the résumé links survive a resume_url without a trailing slash"
about="$work/site/about/index.html"
[ -f "$about" ] || about="$work/site/about.html"
grep -qF '/resume/resume.pdf"' "$about" || fail "the résumé PDF link lost its slash: $(grep -o 'href="[^"]*resume[^"]*pdf"' "$about" | head -1)"
echo "ok"

echo "== Portfolio cards fall back to English per Project"
notices() { grep -o 'class="project-card__fallback"' "$work/site/$1/index.html" | wc -l | tr -d ' '; }
vi="$work/site/vi/work/index.html"
grep -q "FIXTURE bản dịch tiếng Việt." "$vi" || { echo "FAIL: /vi/work/ does not show the Vietnamese translation" >&2; exit 1; }
[ "$(notices vi/work)" = 5 ] || { echo "FAIL: /vi/work/ has $(notices vi/work) notices, expected 5 (all but fixture-old)" >&2; exit 1; }
[ "$(notices zh/work)" = 6 ] || { echo "FAIL: /zh/work/ has $(notices zh/work) notices, expected 6 (no Project is in Chinese)" >&2; exit 1; }
[ "$(notices work)" = 0 ] || { echo "FAIL: /work/ shows the English-fallback notice" >&2; exit 1; }
echo "ok"

# 4. Case studies, built by _layouts/case-study.html from the fixture pages in
#    script/fixtures/translated-pages. check-site.rb has already held their
#    lang, og:locale, switcher, hreflang, back link and call to action, and
#    that each card's Case study link stays in its language.
echo "== the Featured card links to its Case study on every language's Portfolio"
for prefix in "" /vi /zh; do
  page="$work/site$prefix/work/index.html"
  ruby -e 'print File.read(ARGV[0])[%r{<article\b[^>]*id="project-fixture-featured".*?</article>}m].to_s' "$page" \
    | grep -qF "data-link-type=\"case-study\" href=\"$prefix/work/fixture-featured/\"" \
    || fail "the Featured card on $prefix/work/ does not link to $prefix/work/fixture-featured/"
done
echo "ok"

echo "== a Case study states the Role and Services from its Project's data"
study="$work/site/work/fixture-featured/index.html"
grep -qF 'FIXTURE problem heading (en)' "$study" || fail "the Case study lost its body"
grep -q 'class="case-study__role"[^>]*>Author<' "$study" || fail "the Case study does not state the Role"
grep -qF "$(ruby -ryaml -e 'print YAML.load_file(ARGV[0])["llm-rag"]["en"]["name"]' "$repo/_data/portfolio/services.yml")" "$study" \
  || fail "the Case study does not name its Service"
zh_study="$work/site/zh/work/fixture-featured/index.html"
grep -qF "$(ruby -ryaml -e 'print YAML.load_file(ARGV[0])["llm-rag"]["zh-TW"]["name"]' "$repo/_data/portfolio/services.yml")" "$zh_study" \
  || fail "the zh Case study does not name its Service in Chinese"
echo "ok"

# The Chinese version is Traditional Chinese as written in Taiwan, and says so.
# A bare lang="zh" names neither script nor region: screen readers may pick a
# mainland voice, browsers may draw shared characters in their Simplified-style
# forms, and Google cannot tell this is the Taiwan page. Its URL stays /zh/
# (ADR 0001); only the language it declares is zh-TW.
echo "== the Chinese pages declare Traditional Chinese for Taiwan"
for page in work/index.html work/fixture-featured/index.html; do
  grep -q '<html lang="zh-TW"' "$work/site/zh/$page" || fail "/zh/$page does not declare lang=\"zh-TW\""
done
grep -qF 'hreflang="zh-TW" href="https://' "$work/site/work/index.html" \
  || fail "/work/ does not point crawlers at the Chinese page as zh-TW"
echo "ok"

echo "== a Private project's Case study offers a demo, never its code"
private_study="$work/site/work/fixture-private/index.html"
grep -qF 'https://example.test/private-demo' "$private_study" || fail "the Private Case study lost its demo link"
grep -qF 'https://example.test/private-code' "$private_study" && fail "the Private Case study renders its code link"
grep -qF 'href="#portfolio-cta-heading"' "$private_study" || fail "the Private Case study has no on-request note pointing at the call to action"
vi_private="$(ruby -e 'print File.read(ARGV[0])[%r{<article\b[^>]*id="project-fixture-private".*?</article>}m].to_s' "$work/site/vi/work/index.html")"
grep -qF 'data-link-type="case-study"' <<<"$vi_private" && fail "the Private card on /vi/work/ links to a Case study that has no vi version"
echo "ok"
