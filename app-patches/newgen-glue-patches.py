#!/usr/bin/env python3
"""App-side glue patches for the wasm-drupal-newgen served app.

1. Deviation D15: wrap the `wasm_sapi_cgi_init` ccall in try/catch in
   PhpCgiWebBase.mjs + PhpCgiBase.mjs. Upstream's wasm_sapi_cgi_init is
   only `putenv("USE_ZEND_ALLOC=0")` (sapi/cgi/cgi_main.c), which pib_init
   already performs; cli/embed worker binaries lack the export entirely and
   without the shim their init chain dies (every request 500s).

2. Neutralise the three `reportUndefinedSymbols()` call sites in the
   generated glue (php8.4-worker.mjs, php8.4-cgi-worker.mjs). It is
   diagnostic-only and crashes (`Cannot read properties of undefined
   (reading 'value')`) while loading side modules for binaries whose export
   surface changed (e.g. the CGI-SAPI experiment build).

Usage: ./newgen-glue-patches.py <dir-with-public/>
Idempotent. After editing glue, rebuild the bundle AND clear
node_modules/.cache or webpack serves stale transforms.
"""
import sys, os

D = sys.argv[1] if len(sys.argv) > 1 else '.'

SHIM_OLD = """			await php.ccall(
				'wasm_sapi_cgi_init'
				, 'number'
				, []
				, []
				, {async: true}
			);"""
SHIM_NEW = """			try {
				await php.ccall(
					'wasm_sapi_cgi_init'
					, 'number'
					, []
					, []
					, {async: true}
				);
			} catch (e) {
				// Deviation D15: our worker binary (cli/embed build) does not carry the
				// CGI SAPI export; upstream's wasm_sapi_cgi_init is putenv-only and
				// pib_init already performs the same putenv, so tolerating its absence
				// is safe.
				console.warn('wasm_sapi_cgi_init unavailable; continuing (pib_init did putenv)', e);
			}"""

for f in ('PhpCgiWebBase.mjs', 'PhpCgiBase.mjs'):
    p = os.path.join(D, f)
    if not os.path.exists(p):
        print(f'{f}: absent, skipped'); continue
    s = open(p).read()
    if 'Deviation D15' in s:
        print(f'{f}: shim already present'); continue
    assert SHIM_OLD in s, f'{f}: init ccall block not found'
    open(p, 'w').write(s.replace(SHIM_OLD, SHIM_NEW, 1))
    print(f'{f}: D15 shim applied')

NEUT = [
    ('if(!flags.allowUndefined){reportUndefinedSymbols()}',
     'if(0){reportUndefinedSymbols()}'),
    ('if(!dynamicLibraries.length){reportUndefinedSymbols();return}',
     'if(!dynamicLibraries.length){return}'),
    ('await loadDynamicLibrary(lib,{loadAsync:true,global:true,nodelete:true,allowUndefined:true})}reportUndefinedSymbols()',
     'await loadDynamicLibrary(lib,{loadAsync:true,global:true,nodelete:true,allowUndefined:true})}'),
]
for f in ('php8.4-worker.mjs', 'php8.4-cgi-worker.mjs'):
    p = os.path.join(D, f)
    if not os.path.exists(p):
        print(f'{f}: absent, skipped'); continue
    s = open(p).read()
    n = 0
    for old, new in NEUT:
        if old in s:
            s = s.replace(old, new)
            n += 1
    open(p, 'w').write(s)
    print(f'{f}: neutralised {n}/3 reportUndefinedSymbols call sites')