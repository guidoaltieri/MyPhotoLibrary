#!/usr/bin/env python3
"""Controlla la copia: ogni foto di prova deve trovarsi nella destinazione, identica e una volta sola."""
import collections
import hashlib
import pathlib
import sys

seed, dest = map(pathlib.Path, sys.argv[1:])


def digests(d):
    return collections.Counter(hashlib.sha256(p.read_bytes()).hexdigest() for p in d.rglob("*") if p.is_file())


a, b = digests(seed), digests(dest)
missing, twice = [h for h in a if h not in b], [h for h, n in b.items() if n > a.get(h, 1)]
for d in sorted(p for p in dest.rglob("*") if p.is_dir()):
    print(f"{sum(1 for f in d.iterdir() if f.is_file()):4}  {d.relative_to(dest)}")
print(f"originali {sum(a.values())}, copiati {sum(b.values())}, mancanti o diversi {len(missing)}, doppi {len(twice)}")
sys.exit(bool(missing or twice))
