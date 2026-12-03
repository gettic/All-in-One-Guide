# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 gettic
# Unpacks the walking grid of a LOCAL Shortest Path Forever copy (https://github.com/cjber/shortest-path-forever,
# GPL-3.0-or-later, by Cillian Berragan) for tools\import\walkbake.lua. Its Nav\Nav<map>_<n>.lua files hold each
# cluster's fields as base64 + zlib text; this writes them as raw files <cache>\<map>\<cluster key>.<field>, plus
# <cache>\stamp.txt (the SPF version). Data only: no SPF code is run, nothing is written into the repository.
# Run with Python's isolated mode:
#   python -I tools/import/spf-unpack.py <SPF folder> <cache folder>
import base64, glob, os, re, sys, zlib

def main():
    if len(sys.argv) != 3:
        print('usage: python -I spf-unpack.py <SPF folder> <cache folder>')
        return 2
    spf, cache = sys.argv[1], sys.argv[2]
    navdir = os.path.join(spf, 'Nav')
    if not os.path.isdir(navdir):
        print('no Nav folder in ' + spf)
        return 1
    version = '?'
    toc = os.path.join(spf, 'ShortestPathForever.toc')
    if os.path.isfile(toc):
        with open(toc, 'r', encoding='latin-1') as fh:
            for line in fh:
                m = re.match(r'^## Version:\s*(\S+)', line)
                if m:
                    version = m.group(1)
    pat = re.compile(r'^data\.packed\.(\w+)\[(\d+)\] = \{(.*)\}\s*$')
    total = 0
    for path in sorted(glob.glob(os.path.join(navdir, 'Nav*_*.lua'))):
        mapid = re.match(r'^Nav(\d+)_\d+\.lua$', os.path.basename(path))
        if not mapid:
            continue
        out = os.path.join(cache, mapid.group(1))
        os.makedirs(out, exist_ok=True)
        with open(path, 'r', encoding='latin-1') as fh:
            for line in fh:
                m = pat.match(line)
                if not m:
                    continue
                field, key = m.group(1), m.group(2)
                if not re.match(r'^[a-z]+$', field):
                    continue
                data = b''.join(zlib.decompress(base64.b64decode(b)) for b in re.findall(r'"([^"]*)"', m.group(3)))
                with open(os.path.join(out, key + '.' + field), 'wb') as o:
                    o.write(data)
                total += len(data)
    with open(os.path.join(cache, 'stamp.txt'), 'w', encoding='ascii') as fh:
        fh.write(version + '\n')
    print('SPF %s: %.1f MB unpacked into %s' % (version, total / 1048576, cache))
    return 0

if __name__ == '__main__':
    sys.exit(main())
