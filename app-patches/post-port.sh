#!/bin/sh
# Post-port fixes for the php-wasm 0.2.x generation that the npm packages
# do not ship or ship broken. Run from inside work/wasm-drupal-newgen after
# `npm install` (postinstall has already rsynced .mjs/.so/.wasm into public/).
set -eu
cd "$(dirname "$0")/../../work/wasm-drupal-newgen/public"

# 1) The php-wasm npm package ships php8.X-web.mjs / php8.X-node.mjs but NOT
#    the worker-SAPI variant that PhpWorker.mjs dynamically imports
#    (./php8.X-worker.mjs). Alias the web variant until a real worker build
#    exists (see RESULTS.md — the alias only half-works; single-run limitation).
for v in 8.0 8.1 8.2 8.3 8.4 8.5; do
	cp -f "php$v-web.mjs" "php$v-worker.mjs"
done

# 2) The emscripten web/worker builds reference `document`/`window` at module
#    evaluation (var specialHTMLTargets=[0,document,window]). Workers and
#    service workers have neither. Shim a inert document and repoint the
#    specialHTMLTargets array at worker-safe globals.
for f in php8.*-worker.mjs php8.*-cgi-worker.mjs; do
	python3 - "$f" << 'EOF'
import sys
f = sys.argv[1]
s = open(f).read()
if 'specialHTMLTargets=[0,document,window]' in s:
    if not s.startswith("if (typeof globalThis.document"):
        shim = """if (typeof globalThis.document === 'undefined') {
  // Worker/SW shim: the emscripten web variant references `document` at module
  // evaluation (specialHTMLTargets). Workers have no document; inert stub.
  globalThis.document = {
    currentScript: undefined, body: null, documentElement: null,
    fullscreenEnabled: false, webkitFullscreenEnabled: false, fullscreenElement: null,
    getElementById: () => null, querySelector: () => null, querySelectorAll: () => [],
    addEventListener: () => {}, removeEventListener: () => {},
    createElement: () => ({ getContext: () => null, style: {}, addEventListener: () => {} }),
  };
}
"""
        s = shim + s
    s = s.replace('specialHTMLTargets=[0,document,window]',
                  'specialHTMLTargets=[0,globalThis,globalThis]')
    open(f, 'w').write(s)
    print('shimmed', f)
EOF
done

echo "post-port fixes applied"