# kycle.app

The marketing site for Kycle: one static page, with no build step and no server code.

- `public/` is everything that gets deployed: `index.html`, `styles-2.css`, `demo-2.js` (optional
  enhancement; the page reads and downloads without it), `nojs-2.css` (loaded only when JavaScript is
  off, so the still can use the space for the controls), the self-hosted Archivo font with its SIL Open Font
  License, images, `404.html`, `_headers` (Cloudflare Pages headers: a strict Content-Security-Policy
  that allows only same-origin files, HSTS, and cache rules) and `_redirects` (the `/download` link).
- `public/img/win/` holds the twelve window pictures of the demo and `public/img/shots/` the screenshots.
  All of them are cut from the press kit's stills of Kycle 1.0.0 (the fictional demo scene of
  `src/debug/DemoScene.swift`); no other screen captures are used. The demo's app icons are drawn in
  `index.html` from the same geometry as `src/debug/DemoSceneArt.swift`.
- `og/og.html` is the source of the social card, `public/img/og-2.jpg` (1200 × 630).
- `PRODUCT.md`, `DESIGN.md` and `.impeccable/` record the product facts and design decisions the page
  is held to. They are not deployed.

The page makes no requests to other servers: no analytics, no web fonts from a CDN, no embeds. Keep it
that way; the CSP in `_headers` blocks anything else.

## Preview

Any static file server pointed at `public/` works, for example from the repository root:

```sh
python3 -m http.server 8000 --directory site/public
```

Then open http://localhost:8000. Paths are root-relative (`/styles-2.css`), so open it through a server
rather than as a file.

### Check the demo

Start with the switcher open. On a wide screen, search for `launch` to find four windows.
Search for `Editor` to find two by app name. On a phone only four windows participate,
and `launch` finds the budget. The other eight background images load on demand when
the demo grows wide enough. These are case-insensitive substring matches against the
fictional scene. Kycle itself also ranks fuzzy matches. Search runs entirely in the page.

- Before using Tab to navigate, hold Option and press Tab twice. Press S, release Option
  and type. Use Down and Return to bring a match forward. Reopen the list and check the order.
- Enter a query with no matches. Return leaves the desktop alone. Clear restores the list.
  Escape from search returns to the list, and another Escape closes it.
- Try each style with a single match and with no matches. Rotate a phone or resize the window.
  The count, selected tile and full title should follow the visible results.
- With JavaScript off, check that the still, caption and download links work without controls.

## Deploy

The site is a Cloudflare Pages project named `kycle`, served at https://kycle.app; `www.kycle.app` redirects
there (set up outside this repository).
It is deployed by uploading `public/` from a checkout; pushing to the repository does not deploy it.

Cloudflare's Web Analytics (automatic setup) is off for the kycle.app zone; keep it off, and after a deploy
check that the live HTML has no `cloudflareinsights` script tag. When it is on, Cloudflare injects that
script into every page. The page's CSP blocks it, but the privacy section says "This site has no analytics
either", and the injected tag would make that false. It is a dashboard setting, not something in this
repository.

```sh
CLOUDFLARE_API_TOKEN=<token> npx wrangler@4.169.1 pages deploy site/public --project-name kycle --branch main
```

The token needs Account → Cloudflare Pages → Edit. `--branch main` makes it the production deployment; any
other branch name gives a preview address under `kycle.pages.dev`.

How it was set up, in case it has to be done again:

- `wrangler pages project create kycle --production-branch main --force`. Without `--force`, current wrangler
  versions try to create a Workers project instead.
- The custom domains were attached through the Pages API, and each has a proxied CNAME to `kycle.pages.dev`
  in the kycle.app zone. Adding them needs a token with Zone → DNS → Edit as well.

Cloudflare Pages reads `public/_headers` and `public/_redirects`, and serves `public/404.html` for unknown
paths, on its own. On a preview deployment of this rebuild, `/download`, the cache rules, the other headers
and the 404 status all behaved as these files say.

## Releasing

Every Download button on the site points at `/download`, which `public/_redirects` sends to the current
release archive on GitHub. When a release ships, in the same change:

1. Update the `/download` line in `public/_redirects` to the new tag and file name.
2. Update the version, file name and size where the page states them in `public/index.html`: the hero's
   download details (file name and size), the first install step (file name) and the closing line (version and
   size).
3. Deploy.

`styles-2.css`, `nojs-2.css` and `demo-2.js` are served with `max-age=0, must-revalidate`, so a deploy
reaches returning visitors at once, and ordinary edits keep their names. They were renamed once (from
`styles.css`, `nojs.css` and `demo.js`) because the first deploys served those with a four-hour lifetime, and
a returning visitor could get new HTML with the old script. A name has to change again only if a version of
the file was ever served with a lifetime (any `max-age` above 0, or `immutable`), for example after a change
to these cache rules; then change it in `index.html` and `404.html` and in `_headers` together. Images are
cached for a week and the font for a year, so a changed image gets a new file name (`og-2.jpg` becomes
`og-3.jpg`), or returning visitors and link previews can keep the old picture for a week or more.
