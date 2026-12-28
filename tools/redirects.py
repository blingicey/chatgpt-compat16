#!/usr/bin/env python3
"""The names apps are redirected to (apps/*/data/redirect_*.tsv) and how libGPTCompat16 exports them.

usage: redirects.py <dylib_without_stubs> <alias_list> <defined_list>
Most are exported by their source under that very name. A Swift function that returns an opaque type also needs the
description of that type under a name we can choose, which only a linker alias gives. Appends to both lists and ends
with an error if an app would be sent to a name the library lacks.
"""
import glob, re, subprocess, sys

ALIASES = {
    '_cc16_highPriorityGesture': r'_\$s7SwiftUI4ViewP\w*23cc16HighPriorityGesture_\w*lF',
    '_cc16_highPriorityGestureType': r'_\$s7SwiftUI4ViewP\w*23cc16HighPriorityGesture_\w*lFQOMQ',
}

def main(dylib, alias_list, defined_list):
    exported = set(subprocess.run(['nm', '-gUj', dylib], capture_output=True, text=True, check=True).stdout.split())
    wanted = set()
    for path in glob.glob('apps/*/data/redirect_*.tsv'):
        with open(path, encoding='utf-8') as f:
            wanted |= {line.split('\t')[1].strip() for line in f if line.strip() and not line.startswith('#')}
    aliases, missing = [], []
    for name in sorted(wanted):
        if name in exported: continue
        found = [s for s in exported if name in ALIASES and re.fullmatch(ALIASES[name], s)]
        if len(found) == 1: aliases.append((found[0], name))
        else: missing.append((name, found or [s for s in exported if 'HighPriorityGesture' in s]))
    if missing: sys.exit(f'error: redirected names without an export: {missing}')
    with open(alias_list, 'a') as a, open(defined_list, 'a') as d:
        for source, name in aliases: a.write(f'{source} {name}\n')
        for name in sorted(wanted): d.write(name + '\n')
    print(f'redirected names: {len(wanted)}, by alias {len(aliases)}')

if __name__ == '__main__': main(*sys.argv[1:])
