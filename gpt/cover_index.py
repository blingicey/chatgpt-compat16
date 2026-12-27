"""Inventory SDK names and compatibility aliases only. Run after a simulator build."""
import subprocess
from pathlib import Path

build = Path('build/iphonesimulator')
aliases = {b: a for a, b in (s.split() for s in (build/'aliases.txt').read_text().splitlines())}
exports = set((build/'exported.txt').read_text().split())
names = sorted({s.split()[1] for p in Path('apps/chatgpt342/data').glob('report_*.txt')
                for s in p.read_text().splitlines() if s.startswith(('F\t_$s', 'D\t_$s', 'A\t_$s'))})

def demangle(symbols):
    return subprocess.check_output(['xcrun', 'swift-demangle', '--compact'], text=True,
                                   input=''.join(s[1:]+'\n' for s in symbols)).splitlines()

ours = [aliases.get(s, s) for s in names]
sdk, shim = demangle(names), demangle(ours)
assert len(names) == len(sdk) == len(shim)
for i, name in enumerate(names):
    print(name, sdk[i], shim[i] if name in exports else 'NULL', sep='\t')
