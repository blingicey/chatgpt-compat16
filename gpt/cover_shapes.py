"""Decode only type identifiers from the app's Swift symbolic references.
Usage: python gpt/cover_shapes.py path/to/ChatGPT.app (after cover_report.py).
No raw type strings, code, user values or resource names are copied.
"""
from collections import defaultdict
import csv
from pathlib import Path
import re
import struct
import sys

from cover_scan import ROOT, Binds, MachO
import json


def identifier(s):
    return s if re.fullmatch(r'[A-Za-z_]\w{0,100}', s) else '?'


def sdk_type(s):
    # Swift substitutions do not need to be expanded for nominal references.
    v = re.sub(r'^_\$s(?:7SwiftUI|12CoreGraphics|15_MapKit_SwiftUI|10Foundation|5UIKit|s)', '', s)
    v = v.removeprefix('So')
    head = re.match(r'(\d+)([A-Za-z_][A-Za-z0-9_]*)', v)
    if not head:
        return '?'
    name = head[2][:int(head[1])]
    if name in ('View', 'VisualEffect', 'Transition', 'Shape', 'ForEach', 'Group', 'ModifiedContent'):
        hit = re.search(r'E(\d+)([a-zA-Z_]\w*)', v)
        if hit:
            name += '.' + hit[2][:int(hit[1])]
    return name


def decode(m, binds, start, position):
    base = m.text[0] - m.text[2]
    def rel(off):
        return off + struct.unpack_from('<i', m.m, off)[0]
    tokens = []
    anchor = 0
    i = start
    while m.m[i]:
        if i == position:
            anchor = len(tokens)
        c = m.m[i]
        if c < 24:
            p = rel(i + 1)
            if c == 1 and 0 <= p < len(m.m)-16:
                word = identifier(m.cstr(rel(p+8)+base, 120))
            elif c == 2 and p+base in binds:
                word = sdk_type(binds[p+base][0])
            else:
                word = '?'
            tokens.append(word)
            i += 5
        elif c < 32:
            i += 9
        else:
            # Standard nominal substitutions only. Omit compressed backreferences.
            if c == ord('S'):
                short = {105:'Int', 98:'Bool', 100:'Double', 83:'String', 103:'Optional', 97:'Array',
                         68:'Dictionary', 104:'Set', 117:'UInt', 102:'Float'}.get(m.m[i+1])
                if short:
                    tokens.append(short)
                    i += 1
            i += 1
    # Sequence in the metadata, not a reconstruction of the Swift syntax tree.
    return ' '.join(tokens[max(0,anchor-3):anchor]+['['+tokens[anchor]+']']+tokens[anchor+1:anchor+19])


def main():
    images = re.search('BINARIES="(.*)"', (ROOT/'app.env').read_text())[1].split()
    paths = {tag: Path(sys.argv[1])/name for tag, name in (x.split('=') for x in images)}
    data = json.loads(Path('.ci/local/sites.json').read_text())
    rows = defaultdict(list)
    for r in csv.DictReader(Path('gpt/cover_imports.tsv').open(encoding='utf8'), delimiter='\t'):
        if r['target'] != 'NULL':
            rows[r['target']].append(r)
    opened = {}
    hits = 0
    with Path('gpt/cover_shapes.tsv').open('w', encoding='utf8', newline='') as stream:
        out = csv.writer(stream, delimiter='\t', lineterminator='\n')
        out.writerow('target test source image origin reference owner identifiers'.split())
        for target, entries in rows.items():
            choices = []
            for r in entries:
                tag = r['image']
                records = data[tag][r['symbol']]
                for priority, kind in enumerate(('body','field','assoc','witness','call','keypath','add','ldr','descriptor')):
                    for pc, owner, origin in records.get(kind, []):
                        choices.append((priority, owner == '?', tag, origin, pc, kind, owner))
            label = entries[0]['case'] or entries[0]['baseline']
            if not choices:
                out.writerow([target, label, 'import', entries[0]['image'], '', '', '?', '—'])
                continue
            seen = set()
            for priority, _, tag, origin, pc, kind, owner in sorted(choices):
                if (tag, origin) in seen:
                    continue
                seen.add((tag, origin))
                sequence = '—'
                if priority <= 2:
                    if tag not in opened:
                        opened[tag] = (MachO(paths[tag]), Binds(paths[tag]).binds)
                    sequence = decode(*opened[tag], origin, pc)
                    if len(seen) == 1:
                        hits += 1
                out.writerow([target, label, kind, tag, hex(origin), hex(pc), owner, sequence])
                if priority >= 3 or len(seen) == 4:
                    break
    print('Targets with a symbolic type sample:', hits, '/', len(rows))


if __name__ == '__main__':
    main()
