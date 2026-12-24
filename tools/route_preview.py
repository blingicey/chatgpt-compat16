"""Inventory explicit offline UI preview and snapshot entry point names only.

Run on the private CI input before simulator installation. Never emit arbitrary
strings, URL components, IDs, executable bytes or session information.
"""
import re
import struct
import sys
from collections import Counter
from pathlib import Path

# Only accept short, identifier-shaped literals, in UI-related namespaces.
identifier = re.compile(rb"-{0,2}[A-Za-z][A-Za-z._-]{3,78}")
preview = re.compile(r"uitest(?:ing)?|snapshot(?:test|mode)|previewmode|offlinepreview|"
                     r"(?:chat|conversation|message|screen)(?:preview|demo|fixture|mock)|"
                     r"(?:preview|demo|fixture|mock)(?:chat|conversation|screen|message)|"
                     r"launch(?:preview|fixture)|demomode|localpreview", re.I)
sensitive = re.compile(r"access|account|credential|password|token|cookie|secret|keychain|auth|attest|"
                       r"session|nonce|private|payment|email|device|userid|sign.?in|login|purchase", re.I)


def inventory(path):
    raw = path.read_bytes()
    if raw[:4] != b'\xcf\xfa\xed\xfe':
        print('unsupported container')
        return
    found = Counter()
    off = 32
    for _ in range(struct.unpack_from('<I', raw, 16)[0]):
        cmd, size = struct.unpack_from('<II', raw, off)
        if cmd == 0x19 and raw[off+8:off+24].rstrip(b'\0') == b'__TEXT':
            for index in range(struct.unpack_from('<I', raw, off+64)[0]):
                h = off + 72 + 80 * index
                section = raw[h:h+16].rstrip(b'\0')
                if section not in (b'__cstring', b'__swift5_reflstr'):
                    continue
                length, start = struct.unpack_from('<QI', raw, h+40)
                for literal in raw[start:start+length].split(b'\0'):
                    if not identifier.fullmatch(literal):
                        continue
                    name = literal.decode('ascii')
                    if preview.search(name) and not sensitive.search(name):
                        found[(section.decode(), name)] += 1
        off += size
    print('matching literals', len(found))
    for (section, name), count in sorted(found.items())[:120]:
        print(section, name, count)


if __name__ == '__main__':
    for index, f in enumerate(sys.argv[1:]):
        print('MAIN' if index == 0 else 'CGF')
        inventory(Path(f))
