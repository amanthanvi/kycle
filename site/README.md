# kycle.app

The marketing site for Kycle: one static page, with no build step and no server code.

- `public/` is everything that gets deployed: `index.html`, `styles.css`, `demo.js` (optional
  enhancement; the page reads and downloads without it), the self-hosted Archivo font with its SIL Open
  Font License, images, `404.html`, and `_headers` (Cloudflare Pages headers: a strict
  Content-Security-Policy that allows only same-origin files, and cache rules).
- `og/og.html` is the source of the social card, `public/img/og.jpg` (1200 × 630).
- `PRODUCT.md`, `DESIGN.md` and `.impeccable/` record the product facts and design decisions the page
  is held to. They are not deployed.

The page makes no requests to other servers: no analytics, no web fonts from a CDN, no embeds. Keep it
that way; the CSP in `_headers` blocks anything else.

## Preview

Any static file server pointed at `public/` works, for example from the repository root:

```sh
python3 -m http.server 8000 --directory site/public
```

Then open http://localhost:8000. Paths are root-relative (`/styles.css`), so open it through a server
rather than as a file.

## Deploy to Cloudflare Pages

Not deployed yet; the owner reviews first. When approved, in the Cloudflare dashboard create a Pages
project connected to this repository with:

- Framework preset: none
- Build command: none (leave empty)
- Build output directory: `site/public`
- Production branch: `main`

Then add `kycle.app` under the project's Custom domains. Cloudflare Pages reads `public/_headers` and
serves `public/404.html` for unknown paths on its own. A direct upload works too:
`npx wrangler pages deploy site/public --project-name kycle-site`.

## Images and slots

Every picture of the app sits in a slot marked `data-slot`:

| Slot | Where | Holds |
|---|---|---|
| `hero` | the plate under the headline | the interactive HTML switcher, drawn to match the app and labelled as such; 8 made-up windows |
| `search` | under the shortcut card | `img/shots/search-{light,dark}.webp` |
| `style-thumbnails`, `style-app-icons`, `style-titles` | "Three ways to show your windows" | `img/shots/{thumbnails,app-icons,titles}-{light,dark}.webp` |

The screenshots come from the 1.0.0 press kit (`build/press-kit/stills/*-on-dusk.png`, real app over a
made-up scene, transparent outside the panel). Each was encoded with
`cwebp -q 80 -alpha_q 90 -resize <width> 0` at about twice its largest displayed width (2304 px for the
full-width ones, 1200 for App Icons, 900 for Titles); the originals stay outside the repository. A
`<picture>` picks the light or dark capture to match the visitor's theme, and every capture is
lazy-loaded. To swap one, replace both WebP files under the same names and update the `width` and
`height` on its `<img>`.

The landscape and noodle pictures in `public/img/` (used inside the demo's windows) were drawn by
`scripts/assets/generate_illustration_images.py`, the same original artwork as the app's
illustrations, rendered larger and encoded as WebP.

## Regenerating the social card and touch icon

Render `og/og.html` at 1200 × 630 in any headless browser and save it as `public/img/og.jpg`
(quality about 86). `public/img/apple-touch-icon.png` is `assets/icon.svg` rendered at 180 × 180 on
white.

## Font

Archivo (Omnibus-Type, SIL Open Font License 1.1, no Reserved Font Name) from
`google/fonts` at commit `95f4904f`, `ofl/archivo/Archivo[wdth,wght].ttf`, limited to weights
400 to 800 and widths 100 to 125 and subset to Latin with fontTools 4.60.1:

```sh
fonttools varLib.instancer 'Archivo[wdth,wght].ttf' wght=400:800 wdth=100:125 -o Archivo-lim.ttf
pyftsubset Archivo-lim.ttf --unicodes="U+0020-007E,U+00A0,U+00A9,U+00D7,U+2019,U+201C,U+201D,U+2026,U+2009,U+2032" \
  --layout-features="kern,liga,tnum,case,ss01" --flavor=woff2 --output-file=archivo.woff2
```
