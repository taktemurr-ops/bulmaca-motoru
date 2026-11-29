#!/usr/bin/env python3
"""CI 'pool' işinin parçalarını (inci_*.txt) lib/src/data/pearl_pool.dart'a yazar.

Kullanım: python3 tool/pool_build.py <parçaların klasörü>
"""
import pathlib
import sys

src = pathlib.Path(sys.argv[1])
rows = []
for f in sorted(src.glob('inci_*.txt')):
    rows += [r for r in f.read_text().split(';') if r]
seen = {}
for r in rows:
    seed, d, code = r.split(':', 2)
    seen.setdefault((int(seed), int(d)), code)
items = sorted(seen.items())
body = ''.join(f'{s}:{d}:{c};' for (s, d), c in items)
lines = [body[i:i + 100] for i in range(0, len(body), 100)]
out = pathlib.Path(__file__).resolve().parent.parent / 'lib/src/data/pearl_pool.dart'
with out.open('w') as w:
    w.write('// Önceden üretilmiş İnci bölümleri (oyun-inci, kampanya 1–2000). Bu dosya\n')
    w.write('// tool/pool_build.py ile CI "pool" işinin çıktısından üretilir; elle\n')
    w.write('// düzenlemeyin. Satır: "tohum:zorluk:kod;" (kod "x": doğrulamadan geçmeyen\n')
    w.write('// deneme tohumu).\n')
    w.write('// ignore_for_file: prefer_adjacent_string_concatenation\n')
    w.write('const String kPearlPoolData =\n')
    for i, l in enumerate(lines):
        w.write(f"    '{l}'" + (';\n' if i == len(lines) - 1 else '\n'))
    if not lines:
        w.write("    '';\n")
print(f'{len(items)} kayıt, {len(body)} karakter -> {out}')
