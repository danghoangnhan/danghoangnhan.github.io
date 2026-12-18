# danghoangnhan.github.io

[![CI](https://github.com/danghoangnhan/danghoangnhan.github.io/actions/workflows/ci.yml/badge.svg)](https://github.com/danghoangnhan/danghoangnhan.github.io/actions/workflows/ci.yml)
[![Deploy](https://github.com/danghoangnhan/danghoangnhan.github.io/actions/workflows/pages.yml/badge.svg)](https://github.com/danghoangnhan/danghoangnhan.github.io/actions/workflows/pages.yml)

Just some nerd's personal blog — developer, motorcycle enthusiast, cat person.

Mostly programming notes and research write-ups: computer vision and CNNs,
federated learning, LLM papers, and the occasional data-engineering deep dive.
Some hobby posts too, whenever I have time.

Live at **<https://danghoangnhan.github.io>**.

## Running locally

Requires **Ruby 3.4.10** (pinned in [`.ruby-version`](.ruby-version)).

On Windows, install the *Ruby+Devkit* variant — the plain one cannot build
native gems:

```powershell
winget install RubyInstallerTeam.RubyWithDevKit.3.4
```

Then, in a new terminal:

```powershell
gem install bundler
bundle install
bundle exec jekyll serve --livereload
```

The site is served at <http://127.0.0.1:4000>.

If `bundle install` fails building `wdm`, drop it from the `Gemfile` and use
`bundle exec jekyll serve --force-polling` instead.

### Building the way CI does

```powershell
$env:JEKYLL_ENV = "production"
bundle exec jekyll build
```

`JEKYLL_ENV=production` matters — the analytics snippet is gated on it.

### After changing the Gemfile

The lockfile must stay cross-platform or CI cannot resolve the
platform-specific `sass-embedded` gem:

```powershell
bundle lock --add-platform x86_64-linux
bundle lock --add-platform x64-mingw-ucrt
```

## How it is built and deployed

Jekyll 4.4, deployed to GitHub Pages by
[`.github/workflows/pages.yml`](.github/workflows/pages.yml).

This deliberately does **not** use GitHub's classic Pages build or
`actions/jekyll-build-pages` — both pin `github-pages` v232, which means Jekyll
3.10 and a fixed plugin allowlist that silently ignores `jekyll-archives`.
Building from this repository's own `Gemfile` is what makes the category
archives work and keeps the toolchain reproducible.

Pull requests are built by [`ci.yml`](.github/workflows/ci.yml), which also runs
an HTML link check and `script/check-site.rb`, a set of assertions over the built
HTML (hreflang alternates are reciprocal and match the language switcher;
og:locale matches the page language; translated Portfolio pages mark English
fallback cards and localise the Work menu item).
`script/test-site-checks.sh` is that checker's own test; it needs bash and the
bundle. `script/test-content-lint.sh` is the content linter's, for the Portfolio
Project rules; it needs only bash and Ruby.

The Portfolio lives at `/work/`, `/vi/work/` and `/zh/work/`. Everything on it
is data in `_data/portfolio/`: Projects in `projects.yml`, Services and Project
kinds in their own files, every UI string in `strings.yml`, and the Availability
date in `settings.yml`. Labels exist once per language and the linter fails on a
missing one. A Project is written in English and may add `translations:` per
language; without one it shows in English with a "shown in English" notice.

A Featured project (`featured: true`) is shown first and has a Case study in
every language: one Markdown page per language in `_pages/work/`, with
`layout: case-study`, `project:` set to the Project's id, `lang:` and `locale:`,
a `ref:` shared by the three versions, and a permalink under that language's
Portfolio path (`/work/<id>/`, `/vi/work/<id>/`, `/zh/work/<id>/`). The page body
is the prose; Role, Services, links and the call to action come from the data.
The linter fails on a Featured project missing a Case study or a translation in
any language. Add each Case study's URLs to the `--expect-linked` list in CI.

Posts and pages that are translations of each other share a `ref:` in front
matter. Each one then gets an "Also in" switcher to the others and reciprocal
hreflang links, whatever its slug or permalink.

> `htmlproofer` cannot run on Windows — it binds libcurl through `ethon`, and
> there is no `libcurl.dll`. It works on the Linux CI runner, so let the PR
> build do that check.

## Comments

Comments are [giscus](https://giscus.app), backed by GitHub Discussions — no ads
or trackers. Threads live in the repository's **Announcements** category, which is
announcement-format, so only maintainers can open a thread and readers cannot
create discussions just by visiting a post.

`_includes/comments.html` switches on `giscus.repo_id` **and** `giscus.category_id`
both being set, and otherwise falls back to a Disqus embed. Deleting either id from
`_config.yml` and restoring `disqus: 'https-danghoangnhan-github-io'` is therefore a
complete rollback.

The theme is not left to giscus. `data-theme="preferred_color_scheme"` would make
the comment iframe follow the OS while the page follows the reader's stored choice,
so `_includes/comments.html` builds the giscus `<script>` in JS and sets the
resolved theme on it, and `assets/js/theme.js` re-syncs it over `postMessage`.

There is no import path from Disqus to giscus, so anything worth keeping from the
old threads has to come out of the Disqus admin by hand.

## Writing a post

Add a file to `_posts/` named `YYYY-MM-DD-slug.md`:

```yaml
---
layout: post
title: Your title
author: danghoangnhan
categories: [ deep-learning, computer-vision ]
image: /assets/images/something.png
featured: false
hidden: false
---
```

The leading slash on `image:` is required, not stylistic. jekyll-seo-tag only
calls `absolute_url` directly when the path starts with `/`; otherwise it joins
the value onto the post's own URL, so `assets/images/x.png` on `/poolinglayers/`
emits `…/poolinglayers/assets/images/x.png` — a 404 on `og:image`,
`twitter:image` and the JSON-LD alike. `script/lint-content.rb` fails the build on
it.

Categories are lowercase-hyphenated and drive the `/category/<name>/` archive
pages. Existing ones: `cnn`, `computer-vision`, `coursera`, `data-engineering`,
`deep-learning`, `devops`, `federated-learning`, `leetcode`, `llm`,
`reinforcement-learning`. There are no tags — `autopages.tags.enabled` is off and
`categories` is the only taxonomy.

Despite `permalink: /:title/`, a post's URL comes from its **filename** slug, not
its title — `:title` resolves to `page.slug`, which Jekyll derives from the file
name. So retitling a post is safe; **renaming the file changes the URL**, and a
published URL needs a stub in `_redirects/` when it moves (there is a worked
example there).

Every post needs a `description:`. It is the meta description, the Open Graph and
Twitter description, the RSS summary, and the text on the post's card — without
one, all of those silently fall back to the site-wide tagline. A non-English post
also needs `lang:` **and** the matching `locale:` from `_data/languages.yml`; CI
fails the build if one is set without the other.

Start the body at `##`. The post layout already renders `title:` as the page's
only `<h1>`, so an `#` heading in the Markdown makes a second one.

Math is rendered client-side by KaTeX, which loads only on posts that set
`katex: true`; `$$…$$` works in Markdown. Set `mermaid: true` for diagrams.
Both flags are checked by `script/lint-content.rb`: using `$$` or a ```` ```mermaid ````
fence without the matching flag fails the build, because both fail *soft* at
runtime — KaTeX runs with `throwOnError: false` and an unconverted Mermaid fence
is just a code block, so the page ships looking broken with CI green.

## Citing a paper

References live in one shared BibTeX file, `_bibliography/references.bib`. Add an
entry there, then cite it by key:

```markdown
Compound scaling fixes the ratio between the three {% cite tan2019efficientnet %}.

## References

{% bibliography --cited --clear %}
```

`--cited` lists only the papers that post actually cited; `--clear` resets the
per-page key list afterwards, which matters under `jekyll serve` — without it,
deleting a `{% cite %}` leaves the key behind and the reference keeps appearing.

Put the `{% bibliography %}` tag at column 0 with a blank line around it, and
**below** the citations: keys are collected as the `{% cite %}` tags render, so a
bibliography above them comes out empty.

Two things worth knowing:

- A mistyped key renders as the literal text `(missing reference)` — no link, no
  error, exit 0. `script/lint-content.rb` checks every key against the `.bib` for
  exactly this reason. Keys are case-sensitive.
- Editing an entry may not invalidate the disk cache, since jekyll-scholar keys
  its citation cache on the bibtex key alone. If a change to `references.bib`
  does not show up locally, `rm -rf .jekyll-cache`. CI always builds clean.

Adding a citation makes Liquid run over the whole post, including inside fenced
code. If a Mermaid fence uses hexagon nodes (`id{{Text}}`) or a formula contains
`{{`, wrap it in `{% raw %}…{% endraw %}` or Liquid will eat it.

## License

Dual-licensed — see [LICENSE](LICENSE):

- **Code** (layouts, includes, styles, scripts, workflows): MIT
- **Content** (posts, page copy, original images): CC BY 4.0

Figures reproduced from third-party papers or courses belong to their owners and
are not covered by the CC BY grant.
