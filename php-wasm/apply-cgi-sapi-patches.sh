#!/bin/sh
# Apply the CGI-SAPI + FastCGI-stub patch set to a php-wasm tree
# (upstream pin 1e1fb670). This is the *experiment* binary set (build15):
# it links the CGI SAPI into the worker so the serving path's per-request
# `wasm_sapi_cgi_main` ccall resolves. The live stack does NOT need it.
#
# Usage: ./apply-cgi-sapi-patches.sh [path-to-php-wasm-tree]
# Idempotent: each step guards on its own marker.
set -eu
ROOT=${1:-.}
SRC="$ROOT/third_party/php8.4-src"

# 1. Rename the CGI SAPI main: pib.c owns the binary's main(); the request
#    lifecycle is entered via wasm_sapi_cgi_main() -> php_cgi_main_wasm().
python3 - "$SRC/sapi/cgi/cgi_main.c" << 'EOF'
import sys
p = sys.argv[1]
s = open(p).read()
if 'php_cgi_main_wasm' not in s:
    old = """/* {{{ main */
int main(int argc, char *argv[])
{"""
    new = """/* {{{ main */
/* Renamed for the step-07 static-opcache worker build: pib.c provides the
 * binary's main(); the CGI request lifecycle is entered via
 * wasm_sapi_cgi_main() -> php_cgi_main_wasm() instead. */
int php_cgi_main_wasm(int argc, char **argv)
{"""
    assert old in s, 'cgi main not found'
    s = s.replace(old, new, 1)
    old2 = """int EMSCRIPTEN_KEEPALIVE wasm_sapi_cgi_main(int argc, char **argv)
{
	return main(argc, argv);
}"""
    new2 = """int EMSCRIPTEN_KEEPALIVE wasm_sapi_cgi_main(int argc, char **argv)
{
	return php_cgi_main_wasm(argc, argv);
}"""
    assert old2 in s, 'wasm_sapi_cgi_main wrapper not found'
    s = s.replace(old2, new2, 1)
    open(p, 'w').write(s)
    print('cgi_main.c: main renamed')
else:
    print('cgi_main.c: already patched')
EOF

# 2. Link the CGI SAPI objects into the worker binary.
sed -i 's|^PHP_CLI_OBJS=sapi/embed/php_embed\.lo$|PHP_CLI_OBJS=sapi/embed/php_embed.lo sapi/cgi/cgi_main.lo|' "$ROOT/Makefile"
grep -q 'sapi/cgi/cgi_main.lo' "$ROOT/Makefile" && echo 'Makefile: PHP_CLI_OBJS extended'

# 3. FastCGI-plane + process-plat stubs. Without definitions these stay
#    undefined imports and the side-module glue dies in
#    reportUndefinedSymbols() while loading shared libraries.
HERE=$(cd "$(dirname "$0")" && pwd)
for p in "$SRC/ext/pib/pib.c" "$ROOT/source/pib/pib.c"; do
	if [ -f "$p" ]; then
		if grep -q 'fcgi_init' "$p"; then
			echo "$p: stubs already present"
		else
			cat "$HERE/fcgi-stubs.c" >> "$p"
			echo "$p: stubs appended"
		fi
	fi
done

# 4. Configure-cache seed (deviation D10) for a fresh tree.
CACHE=$(ls "$HERE"/configure-cache/*.cache 2>/dev/null | head -1)
if [ -n "$CACHE" ]; then
	mkdir -p "$ROOT/.cache/php-configure/php8.4.1"
	cp "$CACHE" "$ROOT/.cache/php-configure/php8.4.1/"
	echo 'configure cache seeded'
fi

echo 'done. Rebuild: sudo rm -f third_party/php8.4-src/configured && BUILD_IMAGE=farmos-wasm/emscripten-builder:6.0.6 make worker-mjs'