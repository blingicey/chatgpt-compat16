"""Emit simulator shim symbol fingerprints, or compare two text manifests."""
from hashlib import sha256
from pathlib import Path
import subprocess
import sys

LIBS = ['libGPTCompat16', 'libswiftObservation', 'libswiftSynchronization']


def build(root):
    for lib in LIBS:
        output = subprocess.check_output(['nm', '-gUj', root / (lib + '.dylib')])
        for name in sorted(set(output.splitlines())):
            print(lib, sha256(name).hexdigest())
    for name in ('missing_exports', 'missing_data'):
        for sym in sorted(set((root / (name + '.txt')).read_bytes().splitlines())):
            print(name, sha256(sym).hexdigest())


def compare(old, new):
    def load(f):
        rows = f.read_text().splitlines()
        assert rows and all(len(line.split()) == 2 and len(line.split()[1]) == 64 for line in rows)
        return set(rows)
    a, b = load(old), load(new)
    failed = False
    for category in LIBS + ['missing_exports', 'missing_data']:
        x, y = [{s for s in rows if s.startswith(category + ' ')} for rows in (a,b)]
        print(f'{category} base={len(x)} current={len(y)} removed={len(x-y)} added={len(y-x)}')
        if category in LIBS:
            failed |= not x or bool(x-y)
        elif category == 'missing_exports':
            failed |= bool(y)
        else:
            failed |= bool(y-x)
    return int(failed)


if __name__ == '__main__':
    if len(sys.argv) == 2:
        build(Path(sys.argv[1]))
    else:
        raise SystemExit(compare(*map(Path, sys.argv[1:])))
