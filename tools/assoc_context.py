"""Report SDK imports in five failing Swift View.Body metadata records.

Read the original thin arm64 framework on the runner. Never print its path,
strings, code or unknown symbols. Public names are limited to the repository's
missing-import inventory. A static weak binding does not prove a runtime NULL.
"""
import csv
from pathlib import Path
import struct
import sys


# The survey's S3 index is the index into __swift5_proto. Check the owner
# descriptor name too, as a differently linked framework can reorder entries.
TARGETS = {
    3713: b'LabeledSeriesChartView',
    3715: b'ScatterChartView',
    12177: b'HistoryVerticalToolbarTopActions',
    32010: b'CloudBrowserTrackpad',
    60179: b'StockWidgetChart',
}


class Image:
    def __init__(self, buf):
        self.buf = buf
        self.sections = {}
        self.segments = []
        self.fix = None
        if self.unpack('II', 0) != (0xfeedfacf, 0x100000c):
            raise ValueError
        p = 32
        for _ in range(self.u32(16)):
            kind, size = self.unpack('II', p)
            if size < 8 or p + size > len(buf):
                raise ValueError
            if kind == 0x19:
                addr, _, offset, length = self.unpack('QQQQ', p+24)
                self.segments.append((addr, offset, length))
                for j in range(self.u32(p+64)):
                    sec = p + 72 + 80*j
                    name = buf[sec:sec+16].rstrip(b'\0')
                    if name.startswith(b'__swift5_'):
                        self.sections[name] = self.unpack('QQ', sec+32)
            elif kind == 0x80000034:  # LC_DYLD_CHAINED_FIXUPS
                self.fix = self.u32(p+8)
            p += size

    def unpack(self, fmt, off):
        return struct.unpack_from('<'+fmt, self.buf, off)

    def u32(self, off):
        return self.unpack('I', off)[0]

    def offset(self, va):
        for start, off, length in self.segments:
            if start <= va < start + length:
                return off + va - start
        raise ValueError

    def relative(self, field):
        return field + self.unpack('i', self.offset(field))[0]

    def name(self, va):
        start = self.offset(va)
        end = self.buf.find(b'\0', start, start+1024)
        return self.buf[start:end] if end >= start else b''

    def symbolic(self, va):
        """Read only a symbolic type name, skipping embedded NULs in rel32s."""
        start = self.offset(va)
        refs = []
        p = start
        while p-start < 16384:
            code = self.buf[p]
            if not code:
                return self.buf[start:p], refs
            if code <= 0x17:
                target = va + p + 1 - start + self.unpack('i', p+1)[0]
                refs.append((p-start, code, target))
                p += 5
            else:
                p += 9 if code < 0x20 else 1
        raise ValueError

    def imported(self, target):
        # A direct GOT slot from an indirect symbolic reference. Limit decoding
        # to the arm64 DYLD_CHAINED_PTR_64 and _64_OFFSET formats.
        if not self.fix:
            return None
        base = self.fix
        _, starts, imports, strings, count, fmt, compression = self.unpack('7I', base)
        if compression or fmt not in (1, 2, 3):
            return None
        for index, (va, _, size) in enumerate(self.segments):
            if not (va <= target < va+size):
                continue
            if index >= self.u32(base+starts):
                return None
            info = self.u32(base+starts+4+4*index)
            if not info or self.unpack('H', base+starts+info+6)[0] not in (2, 6):
                return None
            raw = self.unpack('Q', self.offset(target))[0]
            ordinal = raw & 0xffffff
            if not raw >> 63 or ordinal >= count:
                return None
            p = base + imports + ordinal * {1: 4, 2: 8, 3: 16}[fmt]
            if fmt == 3:
                entry = self.unpack('Q', p)[0]
                nameoff, weak = entry >> 32, (entry >> 16) & 1
            else:
                entry = self.u32(p)
                nameoff, weak = entry >> 9, (entry >> 8) & 1
            p = base + strings + nameoff
            end = self.buf.find(b'\0', p, p+4096)
            if end >= p:
                return self.buf[p:end], weak
        return None


def report(buf):
    image = Image(buf)
    inventory = Path(__file__).resolve().parents[1] / 'gpt/missing_classified.tsv'
    with inventory.open(encoding='utf8') as f:
        plans = {r['symbol'].encode(): r['plan'] for r in csv.DictReader(f, delimiter='\t')
                 if r['framework'] in ('SwiftUI', 'SwiftUICore', 'Charts')}
    proto, size = image.sections[b'__swift5_proto']
    owners = {}
    for idx, expected in TARGETS.items():
        if (idx+1)*4 > size:
            continue
        cd = image.relative(proto + 4*idx)
        flags = image.u32(image.offset(cd+12))
        if flags & 0x38:
            continue  # only direct local nominal type descriptors
        owner = image.relative(cd+4)
        if image.name(image.relative(owner+8)) == expected:
            owners[owner] = idx

    cursor, size = image.sections.get(b'__swift5_assocty', (0, 0))
    end = cursor + size
    seen = set()
    while cursor + 16 <= end:
        count, stride = image.unpack('II', image.offset(cursor+8))
        following = cursor + 16 + count*stride
        if (count and stride < 8) or following > end:
            print('associated type table incomplete')
            break
        if count:
            raw, refs = image.symbolic(image.relative(cursor))
            idx = next((owners[t] for pos, code, t in refs
                        if pos == 0 and code == 1 and t in owners), None)
            if not refs:  # some compilers use a textual nominal type name
                idx = next((i for i, key in TARGETS.items() if raw.endswith(key+b'V')), None)
            if idx is not None:
                for k in range(count):
                    rec = cursor + 16 + stride*k
                    if image.name(image.relative(rec)) != b'Body':
                        continue
                    seen.add(idx)
                    addr = image.relative(rec+4)
                    body, parts = image.symbolic(addr)
                    # Count pack spellings only in the textual part of the name.
                    text = bytearray(body)
                    for pos, code, _ in parts:
                        text[pos:pos+5] = b'     '
                    print(f'S3/{idx} Body record={rec:#x} type={addr:#x} size={len(body)} '
                          f'references={len(parts)} QP={text.count(b"QP")} Qp={text.count(b"Qp")}')
                    named = 0
                    for pos, code, slot in parts:
                        if code != 2:
                            continue
                        symbol = image.imported(slot)
                        if symbol and symbol[0] in plans:
                            name, weak = symbol
                            print(f'  +{pos:#x} slot={slot:#x} weak={weak} '
                                  f'{plans[name]} {name.decode("ascii")}')
                            named += 1
                    print(f'  inventory_hits={named}')
        cursor = following
    for idx in sorted(TARGETS.keys()-seen):
        print(f'S3/{idx} no matching reflection Body record')


if __name__ == '__main__':
    try:
        report(Path(sys.argv[1]).read_bytes())
    except (OSError, ValueError, IndexError, KeyError, struct.error):
        print('Body evidence unavailable for this image layout')
