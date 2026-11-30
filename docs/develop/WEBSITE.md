# Website

`website/` is Tarven's website: static HTML, CSS and a few JavaScript modules, with no build
step, no framework, no fonts or scripts from elsewhere, no cookies and no tracking.

- `index.html`: what Tarven is and does, the apps, highlights, how it works, screenshots of the
  invented showcase library (`website/screens/`, copies of `docs/assets/screenshots/`), the newest
  release, the downloads and how to start.
- `guide/`: the guide for people, one page per topic with a sidebar of topics and the headings of
  the page. It is written for users; technical details stay in `docs/`.
- `whats-new.html`: every release of every app from GitHub's release list, grouped by product.

The download links, the newest release and What's New are filled in the visitor's browser from
GitHub's public release list (`website/releases.mjs`). Without it, every link opens the releases
page. Release notes are always shown as text, never as HTML.

The site is **private**. It is served by Cloudflare Pages behind Cloudflare Access, so only
approved people can open it. Nothing public links to it. Making it public is the owner's
decision.

## Rules

- No personal data: no names, addresses, email addresses or telephone numbers.
- Nothing loaded from another site except the release list from `api.github.com`. `website/_headers`
  enforces this with a Content Security Policy and also asks search engines to stay out.
- The page lists the same downloads as the README, under the same names.

## Checking it

```sh
node --test "tests/Website/*.test.mjs"
python3 -m http.server 8765 --bind 127.0.0.1 --directory website
```

Then open `http://127.0.0.1:8765`.

## Hosting

The Cloudflare Pages project uses `website` as its output directory and has no build command.
Cloudflare Access has to cover every address of the project before the first deployment: the
custom domain, its `www` name, `<project>.pages.dev` and `*.<project>.pages.dev` (the previews).
Its policy allows only the owner's own email address.
