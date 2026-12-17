#!/usr/bin/env python3
"""Slim + prep a preinstalled farmOS artifact zip (exported via
make-preinstalled-artifact.mjs) for fast browser boots:

  1. drop test/fixture/.git entries (runtime never loads them; extraction
     into IDBFS is the dominant first-load cost),
  2. flip css/js preprocess to TRUE in settings.php (aggregated assets =
     fewer requests per page; first request after boot pays the build).

Usage: slim_artifact.py <in.zip> <out.zip>
"""
import re
import sys
import zipfile

PAT = re.compile(r'/(tests?|Tests|fixtures|Fixture)/')

def main(src_path, out_path):
    src = zipfile.ZipFile(src_path)
    out = zipfile.ZipFile(out_path, 'w', zipfile.ZIP_DEFLATED, compresslevel=6)
    kept = dropped = 0
    for info in src.infolist():
        name = info.filename
        if PAT.search(name) or name.startswith('/.git/') or '/test/' in name:
            dropped += 1
            continue
        data = src.read(name)
        if name == '/web/sites/default/settings.php':
            data = data.decode().replace(
                "['preprocess'] = FALSE", "['preprocess'] = TRUE").encode()
        out.writestr(name, data)
        kept += 1
    out.close()
    print(f'kept {kept}, dropped {dropped}')

if __name__ == '__main__':
    main(*sys.argv[1:3])
