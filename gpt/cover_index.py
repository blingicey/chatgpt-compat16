"""Inventory SDK names and compatibility aliases only. Run after a simulator build."""
import re
import subprocess
from pathlib import Path

build = Path('build/iphonesimulator')
aliases = {b: a for a, b in (s.split() for s in (build/'aliases.txt').read_text().splitlines())}
exports = set((build/'exported.txt').read_text().split())
profile = Path('apps/chatgpt342/data')
primary = {s.split()[1] for p in profile.glob('report_*.txt')
           for s in p.read_text().splitlines() if s.startswith(('F\t_$s', 'D\t_$s', 'A\t_$s'))}
weak = {s.split('\t')[-1] for p in profile.glob('genuine_*.tsv')
        for s in p.read_text().splitlines() if s.startswith('W\t') and re.search('SwiftUI|ViewStyle|UITrait',s)}
names = sorted(primary | weak)


def demangle(symbols):
    return subprocess.check_output(['xcrun', 'swift-demangle', '--compact'], text=True,
                                   input=''.join(s[1:]+'\n' for s in symbols)).splitlines()


ours = [aliases.get(s, s) for s in names]
sdk, shim = demangle(names), demangle(ours)
assert len(names) == len(sdk) == len(shim)
for i, name in enumerate(names):
    print(name, sdk[i], shim[i] if name in exports else 'NULL', sep='\t')
