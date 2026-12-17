# Step 06 — persistence, packaging, E2E. DRAFT: finalize after steps 03/05.
#
# Assembles the final static bundle and serves it; the E2E script then does
# the full journey in a clean browser profile:
#
#   install farmOS on SQLite → smoke-test (dashboard, create a log) →
#   reload → verify data survived (R4) → record timings (R5).
#
# Bundle contents (assembled from earlier steps' outputs):
#   - php.wasm + JS glue            (step 01 generation choice)
#   - extension .so manifests       (step 04 dist/)
#   - farmos-4.0.13-wasm.zip        (step 05)
#   - CGI service worker + install driver (step 03's wasm-drupal fork,
#     public/drupal-cgi-worker.mjs etc.)
#   - persistence shim: OPFS/IndexedDB-backed FS for the SQLite file and
#     sites/default/files (WordPress Playground's approach is the reference)

FROM mcr.microsoft.com/playwright:v1.49.1-jammy

WORKDIR /app

# The wasm-drupal fork (step 03) and assembled bundle are expected at
# build context root via the Makefile's assembly step — see README.
COPY e2e.mjs ./

CMD ["node", "e2e.mjs"]