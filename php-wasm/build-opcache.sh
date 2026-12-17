#!/bin/bash
# Build php8.4-opcache.so as an emscripten SIDE_MODULE against the configured
# php-src tree, following the packages/sqlite static.mak extension recipe
# (phpize -> emconfigure -> static .a -> emcc -shared relink).
# Runs INSIDE the emscripten-builder container (/src = repo root).
set -euxo pipefail

PHP_VERSION=8.4
SRC=/src/third_party/php${PHP_VERSION}-src
EXTDIR=/src/third_party/php${PHP_VERSION}-ext-opcache
OUT=/src/packages/php-wasm/php${PHP_VERSION}-opcache.so

rm -rf "$EXTDIR"
cp -Lprf "$SRC/ext/opcache" "$EXTDIR"
cd "$EXTDIR"

chmod +x "$SRC/scripts/phpize"
"$SRC/scripts/phpize"
[ -f config0.m4 ] && cp config0.m4 config.m4 || true

# Extensions compiled outside the tree need config.h pulled in explicitly.
sed -i 's|#include "php.h"|#include "config.h"\n#include "php.h"\n|g' *.c

# jit/zend_jit.h hard-errors on wasm32 ("JIT not supported on this platform").
# JIT never runs here; pick the ARM64 target so the (dead) backend still
# compiles and every internal zend_jit_* reference resolves at link time.
sed -i 's|# error "JIT not supported on this platform"|# define ZEND_JIT_TARGET_X86   0\n# define ZEND_JIT_TARGET_ARM64 1|' "$EXTDIR/jit/zend_jit.h"

# The mmap(MAP_ANON) shm probe cross-compiles to "no"; seed the cache so
# configure doesn't hard-error on "no supported shared memory caching support".
printf "php_cv_shm_mmap_anon='yes'\nphp_cv_shm_ipc='no'\nphp_cv_shm_mmap_posix='no'\n" > /tmp/config-cache

emconfigure ./configure \
  PKG_CONFIG_PATH="${PKG_CONFIG_PATH:-/src/lib/lib/pkgconfig}" \
  --prefix="/src/lib/php${PHP_VERSION}" \
  --with-php-config="/src/lib/php${PHP_VERSION}/bin/php-config" \
  --cache-file=/tmp/config-cache

# phpize's Makefile links shared objects with plain emcc; force static archives
# so the final link below can apply SIDE_MODULE flags itself.
sed -i 's#-shared#-static#g' Makefile
sed -i 's#-export-dynamic##g' Makefile

# php-src ships jit/ir/minilua as an emscripten node build (blind to host
# paths); rebuild it natively so the dynasm codegen rule can run.
cc "$EXTDIR/jit/ir/dynasm/minilua.c" -lm -o "$EXTDIR/jit/ir/minilua"
chmod +x "$EXTDIR/jit/ir/minilua"

# The x86 backend's _cldemote hack uses asm constraint "S", which wasm clang
# rejects. The block is dead code here (IR_X86_CLDEMOTE never set); swap the
# constraint for a generic one so it compiles.
sed -i 's|"S" (p)|"g" (p)|g' "$EXTDIR/jit/ir/ir_x86.dasc"

# jit/ir/ir.c flushes via __builtin___clear_cache -> llvm.clear_cache,
# unsupported on wasm; there is no instruction cache to flush here.
sed -i 's|__builtin___clear_cache((char\*)(ptr), (char\*)(ptr) + size);|/* wasm: no icache to flush */;|' "$EXTDIR/jit/ir/ir.c"

emmake make -j"${EMCC_CORES:-8}" \
  EXTRA_INCLUDES="-I$SRC -I$SRC/Zend -I$SRC/main -I$SRC/sapi -I$SRC/TSRM -I/src/lib/include"

ls -la .libs/ || true

# opcache is a Zend extension: it exports zend_extension_entry (a DATA
# symbol) and no get_module(). Emscripten side-module dlsym cannot fetch
# data symbols, and php's dl() rejects Zend-only libs outright. Provide a
# function shim so dl() finds get_module and gets the entry pointer back.
cat > "$EXTDIR/opcache_get_module_shim.c" << 'SHIM'
typedef struct _zend_module_entry zend_module_entry;
extern zend_module_entry zend_extension_entry;
zend_module_entry *get_module(void)
{
	return &zend_extension_entry;
}
SHIM
emcc -c -fPIC -O2 -o .libs/opcache_get_module_shim.o "$EXTDIR/opcache_get_module_shim.c"

# Link the object files directly: linking via libtool's opcache.a trips
# wasm-emscripten-finalize ("Fatal: error in parsing input").
if ls .libs/*.o > /dev/null 2>&1; then
  ARCHIVE=$(ls .libs/*.o | grep -v get_module_shim | tr '\n' ' ')
else
  echo "no opcache objects found" >&2
  exit 1
fi

emcc -shared -o "$OUT" -fPIC -flto \
  -sSIDE_MODULE=1 -sEXPORTED_FUNCTIONS='_get_module' \
  -DHAVE_CONFIG_H -O3 -Wl,--whole-archive $ARCHIVE .libs/opcache_get_module_shim.o

ls -la "$OUT"