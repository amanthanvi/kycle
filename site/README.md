# kycle.app

The marketing site for Kycle: one static page, with no build step and no server code.

- `public/` is everything that gets deployed: `index.html`, `styles-4.css`, `demo-4.js` (optional
  enhancement; the page reads and downloads without it), `nojs-3.css` (loaded only when JavaScript is
  off, so the still can use the space for the controls), the self-hosted Archivo font with its SIL Open Font
  License, images, `404.html`, `_headers` (Cloudflare Pages headers: a strict Content-Security-Policy
  that allows only same-origin files, HSTS, and cache rules) and `_redirects` (the `/download` link).
- `public/img/win/` holds the twelve window pictures of the demo and `public/img/shots/` the screenshots.
  All of them are cut from the press kit's stills of Kycle 1.0.0 (the fictional demo scene of
  `src/debug/DemoScene.swift`); no other screen captures are used. The demo's app icons are drawn in
  `index.html` from the same geometry as `src/debug/DemoSceneArt.swift`.
- `public/img/twilight.webp` is an original digital illustration of an alpine lake. The desktop
  and the view comparison share it. The S keys and the closing icon are transparent Blender renders.
- `public/film/kycle-3.mp4` is the 1080p60 web encode of the third Blender cut. The poster
  (`public/img/film-3.webp`) and the 1200 × 630 social card (`public/img/og-4.jpg`) come from
  the same 4K cover. The original social card and its source in `og/og.html` remain available.
  The optional English captions in `public/film/kycle-3.vtt` describe the music and sound effects.
- Music is an edited excerpt of "Dynasty" by EnV. The film and music are licensed under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Keep the attribution and licence
  with the film. The software has its own GPL-3.0 licence.
- `PRODUCT.md`, `DESIGN.md` and `.impeccable/` record the product facts and design decisions the page
  is held to. They are not deployed.

The page makes no requests to other servers: no analytics, no web fonts from a CDN, no embeds. Keep it
that way; the CSP in `_headers` blocks anything else.

## Preview

Any static file server pointed at `public/` works, for example from the repository root:

```sh
python3 -m http.server 8000 --directory site/public
```

Then open http://localhost:8000. Paths are root-relative (`/styles-4.css`), so open it through a server
rather than as a file.

### Check the film

Check that no media is requested on page load. Select **Watch film** and verify playback, sound,
seeking, English captions and the credit. **Try the search** should stop playback, open the demo
in Thumbnails and select `launch` in the search field for editing. Escape, the close button and
a click outside the film should stop playback and return focus to **Watch film**.
Reopening should start at the beginning. With JavaScript disabled, the same link opens the MP4
directly. Keep video files under the Pages asset limit of 25 MiB and serve them locally.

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
- Select **Search for "launch"** and check that the query is selected for editing. Choose
  **Try App Icons** or **Try Titles** and check that all windows return in the requested view.
- Close the Privacy answer and follow its header link a second time. The answer should reopen.
- With JavaScript off, check that the still, caption and download links work without controls.

## Deploy

The site is a Cloudflare Pages project named `kycle`, served at https://kycle.app; `www.kycle.app` redirects
there (set up outside this repository).
It is deployed by uploading `public/` from a checkout; pushing to the repository does not deploy it.

Keep automatic Web Analytics off for the kycle.app zone. The custom domain can inject a
`cloudflareinsights` script even when the Pages preview is clean. The [`no-transform` directive](https://developers.cloudflare.com/web-analytics/get-started/)
in `public/_headers` tells Cloudflare to leave the HTML alone. The CSP also blocks external scripts.
After deploying, check the live home page and a missing URL for the injected tag.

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
2. Update the version, file name and size where the page states them in `public/index.html`: the first
   install step (file name), the install notes (size) and the closing line (version and size).
3. Deploy.

Check `Cache-Control` on **kycle.app** after deploying. The custom domain has served the script and
stylesheets with a four-hour lifetime even when Pages returned `max-age=0`. The `no-cache` directive
requires browsers to check for changes before reusing these files.

If a changed file was served with a positive lifetime and no revalidation requirement, give it a fresh
name. Update its references in `index.html`, `404.html`, `_headers` and the social card source together.
Otherwise returning visitors can get the new HTML with an old script or stylesheet. Give changed media, images
and fonts fresh names too. Media and images are cached for a week and the font for a year.
