# Pins and build invocation

- **php-wasm upstream**: `seanmorris/php-wasm` @ `1e1fb670`.
  (master was at `7e57e58a` on 2026-12-17: one commit past the pin, with
  **zero** opcache issues/work upstream — recon for the static-opcache
  route. Nothing available for free from upstream.)
- **php-src**: 8.4.1 as bundled by that pin (`third_party/php8.4-src`).
- **Builder image**: `farmos-wasm/emscripten-builder:6.0.6`, built from
  `../builder/emscripten-builder.dockerfile` (emsdk 6.0.6).
  Do **not** use the pulled `seanmorris/php-emscripten-builder:latest`:
  its emcc 3.1.68 emits an acorn SyntaxError on vrzno class fields.
  (Deviation D9.)
- **Configure env** (`build.env`, copy over the tree's `.env`; plain `=`
  only — make's include parser rejects `+=`):

  ```
  PHP_VERSION=8.4
  CONFIGURE_FLAGS=--enable-opcache
  EXTRA_CFLAGS=-DHAVE_SHM_MMAP_ANON=1
  ```

- **Configure cache seed** (`configure-cache/47365d0a….cache`, deviation
  D10): pre-seeded autoconf cache lying about the shm probe
  (`php_cv_shm_mmap_anon=yes`, `php_cv_shm_ipc=no`,
  `php_cv_shm_mmap_posix=no`) so opcache's `config.m4` shm gate passes on
  emscripten. Place under `.cache/php-configure/php8.4.1/` before the
  first configure; a later forced reconfigure re-creates it if missing.
- **Build**:

  ```sh
  BUILD_IMAGE=farmos-wasm/emscripten-builder:6.0.6 make worker-mjs
  ```

  Output: `packages/php-wasm/php8.4-worker.mjs` + `.wasm`.
  Force a reconfigure with `sudo rm -f third_party/php8.4-src/configured`
  after touching `ext/*/config.m4` (coarse targets ignore config.m4
  changes). Container-written files are root-owned → `sudo` for edits.
- **Link rules**: link `.libs/*.o` directly; never libtool's `opcache.a`
  (the archive trips `wasm-emscripten-finalize` with
  `Fatal: error in parsing input`).