# Step 07 — php-wasm new generation port (php-wasm 0.2.x / PHP 8.4): PROBE, BLOCKED

Date: 2026-12-16. Status: **probe complete, port blocked upstream**. The
old-generation stack (`work/wasm-drupal`, php-wasm 0.0.9-alpha-25 / PHP 8.3)
remains the working product; this step records what the new generation buys,
what the port required, and the exact defect that blocks completion.

## Why

Perf levers 1 & 3 (PLAN.md): lever 3 = port the harness to a newer php-wasm
generation (PHP 8.4, JSPI, bundled bcmath/exif, retires risk R9's
platform-check bypass); lever 1 = opcache as a side `.so`, which needs the
same emscripten build infrastructure. The "new generation" is the plain
`php-wasm` npm package (0.1.0 / 0.2.0), not the `@php-wasm` scope.

Node-side sanity check (php-wasm 0.2.0, PhpNode): **PHP 8.4.1**, 22 loaded
modules, **bcmath YES, exif YES** (old generation had neither), opcache/sqlite3/
gd/dom absent from the base build (still shipped as per-extension `.so`
packages). Multi-run execution works fine in Node.

## What the port required (all in harness-changes-newgen.patch / post-port.sh)

1. `package.json`: every `php-*` devDependency bumped 0.0.9-alpha-25 → 0.2.0;
   `postinstall` no longer runs patch-package (the old `php-cgi-wasm`
   vHostEntrypoint patch is obsolete — 0.2.0's `PhpCgiBase` handles
   `vHostEntrypoint` natively).
2. `postinstall.sh`: added `rsync node_modules/php-*/*.wasm public` — the new
   workers reference hashed `.wasm` binaries that the old rsync patterns missed
   (webpack build failed with 6 "module not found" errors without this).
3. `php8.X-worker.mjs` alias: `PhpWorker.mjs` dynamically imports
   `./php8.X-worker.mjs`, which the npm package **does not ship** (only
   `-web` and `-node` variants). `post-port.sh` copies the web variant over
   the missing name.
4. Worker/SW evaluation shims: the emscripten builds evaluate
   `var specialHTMLTargets=[0,document,window]` at module load; workers have
   neither global. `post-port.sh` prepends an inert `document` stub and
   repoints the array at `globalThis`. Without this: install worker dies with
   `ReferenceError: document is not defined`, then `window is not defined`,
   and the service worker fails to evaluate.
5. `install-worker.mjs`: `PhpWorker.phpVersion` static no longer exists
   (instance property now, set from `args.version`) — sharedLibs names
   hardcoded to `php8.4-*.so`; `autoTransaction: true` added because the new
   generation only persists IDBFS writes on `commitTransaction()` (the old
   generation committed implicitly — without this the installed site never
   reaches IDB).
6. `drupal-cgi-worker.mjs`: new `CookieJar` constructor takes a raw cookie
   **string** (old harness passed an IndexedDB-backed `CookieMap` object →
   `e.split is not a function` killed SW evaluation); the jar persists itself
   to `/config/.cookies`, so CookieMap is redundant; `set_cookie` action now
   calls `php.cookieJar.store(...)`; `version: '8.4'` passed so the runtime
   substitutes `${PHP_VERSION}` in sharedLibs.

Other API drift observed: `php.readFile()` now returns `Uint8Array` by
default (old generation returned a string).

## What was verified working (headless Chromium, port 8381)

- PHP 8.4.1 runtime boots; install worker boots; both IDBFS mounts
  (`/persist`, `/config`) come up.
- Service worker evaluates and the CGI worker serves Drupal 11.3 core assets
  (hundreds of 200s through `/cgi/drupal/...`).
- IDBFS persistence: 17,522 files synced into the `/persist` IDB database
  (core tree under `/persist/drupal/`).
- Unarchive progress streams through the new `output` event contract
  (`detail` = array of strings, unchanged).

## The blocking defect

**After the first `php.run()`, every subsequent `php.run()` in the worker
silently no-ops: returns exit code 0, produces no stdout/stderr, and causes no
filesystem side effects.** Proven by bisect probes (all run through the same
`_enqueue` path):

- `<?php echo 'BISECT-A';` as the first statement of run #2 → no output.
- `file_put_contents('/persist/bisect.txt', ...)` as run #2 → `analyzePath`
  reports `exists: false` (code did not execute).
- `php.exec()` (the `pib_exec` path) as run #2 → **page crash**.
- The same code sequence in Node (PhpNode, same npm package) runs and prints
  every time → the defect is in the browser worker glue / async (JSPI/asyncify)
  state after the first run, not in PHP or the Drupal code.

Root-cause hypothesis: the aliased web-variant wasm module is not the
worker-SAPI build; its async unwind/rewind state machine desyncs after the
first `pib_run` (likely left in a pending-unwind state, so later `ccall`
calls with `{async: true}` return the default value immediately). The repo's
`worker-mjs` make target only regenerates the *glue* `.mjs` files; the
per-version `php8.X-worker.mjs` wasm loader comes from a separate emscripten
PHP build that the npm packages omit.

## Decision

Port paused. Completing it requires building the worker-SAPI PHP 8.4 wasm
variant in docker/emscripten (`seanmorris/phpwasm-emscripten-builder` tree in
`work/php-wasm-src`) — the same infrastructure lever 1 (opcache `.so`) needs.
One builder run can produce both the worker variant and an opcache `.so`.
Until then the old-generation stack stays the product and R9 (PHP version
deviation) stays open.

## Repro

```sh
cp -r work/wasm-drupal work/wasm-drupal-newgen   # minus node_modules, public/*.wasm
# apply harness-changes-newgen.patch, then:
cd work/wasm-drupal-newgen && npm install && bash ../../steps/07-php-wasm-newgen/post-port.sh
npm run worker:build
# serve public/ on any port; open /drupal.html
```
---

## Update (same session): worker variant BUILT — port complete, opcache still blocked

The builder route (option A) was executed. Results:

### Builder infrastructure

- Pulled `seanmorris/php-emscripten-builder:latest` (emcc **3.1.68**): the PHP
  8.4 worker build compiles but dies in JS post-processing — the bundled acorn
  cannot parse class fields in the vrzno glue (`SyntaxError: Unexpected token`,
  `acorn-optimizer.mjs`). Upstream's own bisect comments in
  `emscripten-builder.dockerfile` mark 3.1.45+ "Broken".
- Built the pinned image instead: `farmos-wasm/emscripten-builder:6.0.6` from
  the repo's `emscripten-builder.dockerfile` (`FROM emscripten/emsdk:6.0.6`).
  Used via `BUILD_IMAGE=farmos-wasm/emscripten-builder:6.0.6 make worker-mjs`.
- `work/php-wasm-src` checked out at tag `v0.2.0`; `.env` (committed here as
  `build.env`) sets `PHP_VERSION=8.4`, `CONFIGURE_FLAGS=--enable-opcache`,
  `EXTRA_CFLAGS=-DHAVE_SHM_MMAP_ANON=1`. Plain `=` assignments only — the
  make include parser rejects `+=` in `.env`.
- opcache's configure hard-errors ("No supported shared memory caching support")
  because the mmap MAP_ANON cross-probe falls back to `no` on wasm32. Fixed by
  pre-seeding the autoconf cache file that configure passes via
  `--cache-file=/src/.cache/php-configure/php8.4.1/<hash>.cache`:
  `php_cv_shm_mmap_anon='yes'`, `php_cv_shm_ipc='no'`, `php_cv_shm_mmap_posix='no'`.
  The file is root-owned (docker-created); write it with sudo.

### Worker variant: SUCCESS

`make worker-mjs` produced `packages/php-wasm/php8.4-worker.mjs` (715 KB) +
`php8.4-worker.mjs.wasm` (12.9 MB) under the pinned toolchain. Copied into
`public/` over the web-variant alias → **the run-after-first-run no-op bug is
gone**: the farmOS preinstalled install now completes end-to-end on the new
generation (~22 s to a rendered site), login form renders, routes serve.

Measured (`timing-probe.mjs`, BASE=http://localhost:8381, ephemeral context):

| stack                  | cold first load | warm requests     |
|------------------------|-----------------|-------------------|
| old gen 0.0.9-alpha-25 | 23.0 s          | 1.3–1.7 s         |
| new gen worker variant | **17.9 s**      | **0.82–0.93 s**   |

### opcache `.so`: builds, does NOT load — left unwired

`build-opcache.sh` (committed here) builds `php8.4-opcache.so` (328 KB side
module) from `ext/opcache` against the configured tree, following the
`packages/sqlite/static.mak` recipe plus four wasm-specific patches:

1. `jit/zend_jit.h` hard-errors on wasm32 ("JIT not supported on this
   platform") → stub both `ZEND_JIT_TARGET_*` macros in the copied tree.
2. Repo ships `jit/ir/minilua` as an emscripten node build blind to host
   paths → rebuild natively (`cc minilua.c -lm`).
3. x86 backend `_cldemote` hack uses asm constraint `"S"` (rejected by wasm
   clang) → swapped to `"g"` in the copied `ir_x86.dasc` (dead code).
4. `jit/ir/ir.c` flushes via `__builtin___clear_cache` → llvm.clear_cache,
   unsupported on wasm → statement stubbed in the copied source.
   Link objects directly (`.libs/*.o`); libtool's `opcache.a` trips
   `wasm-emscripten-finalize` ("Fatal: error in parsing input").

Loading fails for a structural reason, not a build one:

- opcache is a **Zend extension**: it exports `zend_extension_entry` (a DATA
  symbol) and no `get_module`. Emscripten side-module `dlsym` cannot fetch
  data symbols, and PHP's `php_dl()` (ext/standard/dl.c:187-204) explicitly
  rejects Zend-only libraries ("appears to be a Zend Extension…") or, when the
  data fetch also fails, "Invalid library (maybe not a PHP library)".
- A `get_module()` shim returning `&zend_extension_entry` is not viable:
  `php_dl` then reads the struct as `zend_module_entry` (name/zend_api/
  build_id), but `zend_extension` has a different layout → garbage fields.
- The native Zend path (Zend/zend_extensions.c:72) needs exactly the data
  dlsym that emscripten lacks. Upstream gap; needs an emscripten dynamic-linking
  feature (exported data symbols) or an upstream loader change.

Harness gotcha found along the way: **sharedLibs order matters**. With
`php8.4-opcache.so` FIRST in the list the install worker died silently (no
error event at all); LAST it loads (then warns per startup). Current shipped
config lists no opcache at all.

### Deviations added (this update)

- D9: builder image is locally tagged `farmos-wasm/emscripten-builder:6.0.6`
  (built from upstream dockerfile), not published.
- D10: opcache configure cache pre-seeded (`php_cv_shm_mmap_anon='yes'`) —
  a lie about a probe emscripten actually satisfies at runtime via mmap.
- D11: four source-level patches inside the opcache build dir (copy, not the
  shared php-src tree): jit header stub, native minilua, asm constraint swap,
  clear_cache stub.

R9 stays open until the shipping stack moves off the pinned artifact path; the
worker port removes the functional blocker but platform_check bypass and the
8.4-vs-prod question are untouched.

### Postscript (CORRECTED): interactive install stalls on new gen; bypass stays

An earlier revision of this file claimed the platform_check bypass was retired
by installing farmOS from the unpatched codebase on 8.4.1. That claim was
based on a false readiness signal: the probe treated any `/cgi/` URL as
"installed", which also matches the install WIZARD's own redirect. Re-checked
with an IDBFS-level gate (`/persist` must contain `.ht.sqlite` AND
`/web/sites/default/settings.php`), the interactive farmOS install from the
unpatched step-05 zip **never completes on the new generation**: it reaches
`/cgi/drupal/core/install.php` at ~36 s and sits on the first task rows with
zero console errors for minutes (silent hang, same async-unwind family as the
original run-after-first-run bug, but in the CGI-driven task loop). The
preinstalled-artifact path is unaffected.

Consequences:
- the shipped artifact went back to the old neutralized zip until an export
  can be produced from a completed unpatched install (blocked by the stall);
- the platform_check bypass remains required on both generations;
- true shipped-config timings (working zip, ephemeral context): cold 17.3 s,
  warm 0.82-0.88 s — the previously reported 0.38-0.42 s "warm" numbers were
  the wizard page rendering, not Drupal site pages, and are void.

## Static OPcache attempt (2026-12-17, bounded experiment — UNRESOLVED at registration layer)

Goal: cross-request opcode caching inside the long-lived worker. Upstream
(seanmorris/php-wasm master @ 7e57e58a, 1 commit past our pin) has zero
opcache work and zero issues, so this was a from-scratch static build:

- `ext/opcache/config.m4` hard-codes `ext_shared=yes` ("Always build as
  shared") — static build requires patching it, in BOTH copies the configure
  reads (`third_party/php8.4-src/ext/opcache` is what configure uses;
  `third_party/php8.4-ext-opcache` is the outward patch copy). Patched to
  `ext_shared=no` + forced `php_cv_shm_mmap_anon=yes` before the shm gate
  (emscripten cross-probe cannot detect MAP_SHARED|MAP_ANON; it works anyway).
- php-src ships no static registration table: `main/internal_functions*.c`
  are generated at configure time from `$EXT_CLI_STATIC` via `genif.sh`.
  Wiring done by hand: new `ext/opcache/php_opcache.h`
  (`phpext_opcache_ptr -> &accel_module_entry`), un-`static`-ed
  `accel_module_entry`, and an `accel_static_wiring()` shim called from the
  `ZEND_MINIT_FUNCTION(zend_accelerator)` stub (real init lives in
  `accel_startup()`/`accel_post_startup()`, which only fire on the dlopen
  zend_extension path) — globals ctor, `accel_find_sapi()` gate (accepts
  `cgi-fcgi`, the runtime SAPI), `zend_post_startup_cb = accel_post_startup`.
- Build: `BUILD_IMAGE=farmos-wasm/emscripten-builder:6.0.6 make worker-mjs`
  with `sudo rm -f third_party/php8.4-src/configured` forced (coarse targets
  do not track `ext/*/config.m4`). 7 build cycles; wasm 12,891,405 ->
  13,185,472 B. `opcache.enable=1`, `opcache.enable_cli=1`,
  `opcache.validate_timestamps=0`, `opcache.memory_consumption=64` added to
  the workers' ini; `npm run worker:build` rebundled.

Result: compiles, links, symbols and product strings present in the wasm
(verified byte-identical inside the browser via in-page SHA-256), linked
object confirmed fresh (`internal_functions_cli.o` @ 06:57, contains the
opcache slot). BUT the running VM does not register it:
`get_loaded_extensions()` shows the static-only siblings `pib` and `vrzno`
(from the SAME generated array) yet no `Zend OPcache`; no opcache functions;
`opcache.*` ini directives unregistered. `php_register_extensions()` skips
NULL slots silently (`if (*ptr)`) and aborts startup on real failure (site
boots, so not that) — so the runtime slot behaves as NULL despite the fresh
object. Timings flat vs baseline (warm 0.81-0.89 s vs 0.82-0.88 s; cold
~17.7 s vs 17.3 s) — no regression, no gain, because the extension is
inert.

Next diagnostic (not yet run): keepalive debug export dumping the array
slot / calling `zend_register_internal_module` on `accel_module_entry`
directly, or link-level forensics on the data relocation for the slot.

---

# Static OPcache deep-dive (2026-12-17, session 2): registration RESOLVED;
# the old "never registers" conclusion is REVERSED

## Verdict

Statically-linked Zend OPcache **does register and run**. Proven on the
build9 binary (13,186,016 B wasm) from inside the VM via `pib_exec`:

    get_loaded_extensions() -> [..., "Zend OPcache", ...]
    opcache_get_status(false) !== null  -> true

The earlier "builds and links but never registers" conclusion was wrong.
Two probe defects produced it:

1. **Wrong binary probed.** Every deploy of the session so far replaced
   `public/php8.4-worker.mjs` (the page-level / install VM). The *serving*
   VM is a different thing: `service-worker.mjs` -> `drupal-cgi-worker.mjs`
   -> webpack-bundled per-version `php8.4-cgi-worker.mjs`, an upstream npm
   prebuild with its own content-hash wasm (`ac940362…`, 12,942,504 B).
   The serving VM therefore never contained our opcache build. All
   "opcache inert" timings measured the upstream binary all along.
2. **Bad probes.** A keepalive debug export that manually called
   `zend_register_internal_module(&accel_module_entry)` collided with the
   *already successful* startup registration ("Module \"Zend OPcache\" is
   already loaded"); and a bits probe looked up `"Zend OPcache"` in a
   lowercased registry key.

## What the serving path actually requires

`PhpCgiWebBase._request` (public/PhpCgiBase.mjs:1067) enters the request
through `php.ccall('wasm_sapi_cgi_main', …)` — the full CGI SAPI lifecycle
from `sapi/cgi/cgi_main.c`, per request. A `cli/embed` worker build carries
neither the CGI SAPI objects nor the `wasm_sapi_cgi_*` export family
(`wasm_sapi_cgi_init/getenv/putenv/main`), so the init chain dies at
`PhpCgiWebBase.mjs:208` / `PhpCgiBase.mjs:1067` and every request 500s.
Note upstream's `wasm_sapi_cgi_init` is only `putenv("USE_ZEND_ALLOC=0")`
— which `pib_init` already performs — so its absence was pure harness
coupling, not semantics.

## Attempted integration (builds 12–15), kept on disk

Patches (all reproducible from this dir + build-opcache.sh series):

1. `sapi/cgi/cgi_main.c`: `int main(int argc, char **argv)` renamed
   `php_cgi_main_wasm()` (pib.c owns the binary's `main`); the
   `wasm_sapi_cgi_main` wrapper calls the renamed function.
2. Root Makefile: `PHP_CLI_OBJS=sapi/embed/php_embed.lo sapi/cgi/cgi_main.lo`
   so the CGI SAPI objects link into the worker binary.
3. `ext/pib/pib.c` (+ source mirror): no-op stubs for the whole FastCGI
   plane declared in `main/fastcgi.h` (18 symbols) plus `getdtablesize`
   and `posix_spawnp`. Without definitions these stay undefined imports
   and the side-module glue dies in `reportUndefinedSymbols()` while
   loading shared libs (`Cannot read properties of undefined (reading
   'value')`).
4. Glue neutralisation (both php8.4-worker.mjs and php8.4-cgi-worker.mjs):
   the three `reportUndefinedSymbols()` call sites disabled
   (`if(0){…}`, and the empty-dylib early return). It is diagnostic-only.
5. Deviation D15: `try/catch` shim around the `wasm_sapi_cgi_init` ccall in
   public/PhpCgiWebBase.mjs + PhpCgiBase.mjs (harmless once the export
   exists; keeps embed-only binaries servable).

build15 artifact: `packages/php-wasm/php8.4-worker.mjs{,.wasm}`
(13,243,969 B) — instantiates cleanly in both roles.

## Remaining gaps (NOT opcache-specific)

- Page-level VM on build15 dies during the preinstalled fast path with
  `asyncifyStubs.xmlInitParser is not a function` — the libxml side-module's
  asyncify stub table is not built against this binary's export surface.
- Serving VM on build15-cgi 500s inside the CGI lifecycle (same family of
  side-module/asyncify integration issues, different call site).

Both are php-wasm side-module/asyncify integration problems introduced by
changing the binary's export surface, not by opcache.

## Live state after this session

- page-level worker: build4-era backup (`/tmp/worker-backup-good/`,
  12,891,405 B) — no opcache.
- serving worker: upstream `php-cgi-wasm` prebuild restored verbatim
  (`php8.4-cgi-worker.mjs` + `ac940362…wasm`, 12,942,504 B).
- shipped artifact: `farmos-preinstalled.zip` 20,695 entries /
  31,021,905 B; `/web/oc.php` probe stripped; `settings.php` and
  `.ht.sqlite` present; boots to login (admin/admin), ~22 s cold.
- timings unchanged vs baseline (cold ~17.3 s, warm 0.82–0.88 s) — because
  the serving VM still runs the upstream no-opcache binary.

## Next step (if pursued)

Fix the side-module/asyncify integration for a changed export surface
(xmlInitParser stub gap; then the CGI lifecycle 500), re-verify with the
request-log + in-page SHA-256 recipe, then measure cold/warm delta — the
first honest measurement of static opcache on the serving path.
