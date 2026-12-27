# Hushly website

Live at [hushly.whomayank.com](https://hushly.whomayank.com).

Homepage for Hushly: a Mac desktop where the real shortcut hides your personal windows, and an email box for early access.

| Path | What it is |
|---|---|
| `public/index.html` | The page: markup, styles and the desktop |
| `public/privacy.html` | The privacy page, at `/privacy` |
| `public/three.min.js` | three.js 0.158.0. Only the previous homepage used it |
| `public/machine.webp` | Picture from the previous homepage |
| `public/_headers` | Response headers. Search engines are blocked for now |
| `src/worker.js` | Saves early access emails |
| `migrations/` | The signups table |
| `wrangler.jsonc` | Cloudflare settings |

There is no build step.

## Work on it

```sh
cd website
npx wrangler d1 migrations apply hushly-signups --local
npx wrangler dev
```

## Deploy

Push to `main`. Cloudflare deploys this folder: the Worker's root directory is `website`, and its build watch path is `website/*`, so changes to the app don't redeploy the site.

## See who signed up

```sh
npx wrangler d1 execute hushly-signups --remote --command "SELECT * FROM signups ORDER BY created_at DESC"
```

Or open **Storage & databases > D1 > hushly-signups** in the Cloudflare dashboard.

## Before the public launch

1. Remove the `X-Robots-Tag` line in `public/_headers` so search engines can list the page.
2. Add a contact email to `public/privacy.html`. Removal requests go through GitHub issues for now.
3. Replace the early access form with a link to the DMG on GitHub Releases.
