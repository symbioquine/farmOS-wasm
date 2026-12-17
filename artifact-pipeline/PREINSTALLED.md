# Preinstalled artifact pipeline (2026-12-16) — first-load speed

The preview link's first load used to run the whole Drupal installer in
the browser (62–90 s). The harness already supports shipping an
**installed** site instead: `install-site.phpcode` has a `preinstalled`
branch (upstream, used for the mobile demo) that just creates
`sites/default/files/{css,js}` and reports "Installed" — the artifact
zip itself carries the installed site tree.

## Pipeline

1. `make-preinstalled-artifact.mjs` — Playwright: install the farm
   profile in a throwaway browser, go back to the control page (the
   export button only renders in `existing_session` mode), click
   `#export` → harness's `export.phpcode` zips `/persist/<flavor>`
   → download = the installed site zip.
2. `slim_artifact.py <in.zip> <out.zip>` — drop `tests/`, `Tests/`,
   `fixtures/`, `/test/`, `.git/` entries (runtime never loads them;
   extraction into IDBFS is the dominant first-load cost) and flip
   `css/js preprocess` to TRUE in `settings.php` (aggregated assets).
3. Deploy as `public/assets/farmos-preinstalled.zip` in the harness;
   link: `/drupal.html?profile=farm&install-type=preinstalled&artifact=/assets/farmos-preinstalled.zip`.
   (`install-type`/`artifact` URL overrides are our harness change,
   recorded in `steps/03-drupal-core-wasm/harness-changes.patch`.)

## Measured (headless Chromium, fresh browser context each run)

| Stage | First load to dashboard | Warm page requests |
|---|---|---|
| cold installer path | 62–90 s | ~1.6–2.7 s |
| preinstalled (full export, 30,479 files / 43.4 MB) | 38.2 s | same |
| + slim (20,695 files / 31.0 MB) | 24.8 s | same |
| + aggregation flip | 23.0 s (first request ~4–5 s builds aggregates) | 1.3–1.7 s |

## Remaining levers for warm-request speed (not done)

- **opcache as a .so side module**: every request recompiles hundreds
  of included PHP files (no opcache in this php-wasm generation; Drupal's
  own status report asks for it). Build needs the emscripten PHP 8.3
  build tree (~1 h docker, recipe mapped in work/php-wasm-src
  `packages/*/static.mak`). Biggest expected warm win.
- **OPFS-backed FS**: SQLite-on-IDBFS means every query is an async
  IndexedDB transaction. This generation's persist mounts are IDBFS
  only; an OPFS sync-access-handle backend is a package patch (days).
- **Port the harness to the newer php-wasm generation** (JSPI, PHP 8.4):
  also retires the R9 platform-pin bypass. Days-scale; separate
  decision.
## Update 2026-12-16 (CORRECTED): unpatched-codebase artifact NOT possible yet

An export from the unpatched step-05 codebase was attempted on the new-gen
stack and initially believed successful ("installed in 31 s"). That signal
was wrong (a `/cgi/` URL match also fires on the install wizard's redirect):
with a real IDBFS-level completion gate the interactive install stalls on the
first wizard task, so the exported zip lacked `settings.php` and
`.ht.sqlite` and booted into the wizard instead of the site. The deployed
artifact was therefore reverted to the previous neutralized zip (which works:
cold 17.3 s, warm 0.82-0.88 s). The platform_check bypass stays in force
until the newgen interactive-install stall is fixed and a clean export can be
produced. See `steps/07-php-wasm-newgen/RESULTS.md` postscript.
