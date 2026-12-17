#!/bin/sh
# Drop the dead opcache.so entries from both workers' sharedLibs lists.
#
# Why: opcache cannot work as an emscripten side module — native PHP reads
# the *data symbol* zend_extension_entry via dlopen (Zend/zend_extensions.c),
# while php_dl() (ext/standard/dl.c) requires a get_module() *function* and
# rejects Zend-only libs. A .so listed in sharedLibs that fails to load
# writes `Warning: PHP Startup: Unable to load dynamic library
# 'php8.4-opcache.so'` into CGI stdout *before* the Status: line, which
# breaks parseResponse.mjs (TypeError: Invalid name) and 500s the worker.
# A .so listed first that fails kills the worker silently; last it loads.
#
# Static opcache lives in the binary instead (see ../php-wasm/build-opcache.sh).
#
# Usage: ./remove-opcache-so.sh [dir-containing-the-worker-mjs]
set -eu
DIR=${1:-.}
for f in "$DIR/install-worker.mjs" "$DIR/drupal-cgi-worker.mjs"; do
	if [ -f "$f" ]; then
		sed -i '/opcache\.so/d' "$f"
		echo "$f: opcache.so entries removed"
	fi
done