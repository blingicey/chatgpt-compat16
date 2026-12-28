#!/usr/bin/env python3
"""Make an app's own symbols drawable by iOS 16: flatten_symbols.py <Assets.car> [more ...]   (changes the files)

Newer asset tools keep the paths of a custom symbol under a scaled and shifted group (<g id="s" transform="matrix(...)">).
iOS 16's CoreUI takes the paths without that transform, so at sizes that have no stored bitmap the symbol comes out clipped
or blank. Here the transform is applied to the coordinates, so nothing has to be done while the app runs.

The idea and the vertical correction come from px86-dev/Encore-Lite shims/mobile/SymbolTransforms.m at 45d16b3 (GPL-3.0),
which changes the documents as they are parsed. Apps' asset files never belong in this repository or its artifacts.
"""
import os, re, struct, sys

RAISE = float(os.environ.get('CC_SYMBOL_RAISE', 0.09))    # of the canvas height: CoreUI places flattened paths this much too high (checked by T_ClaudeIcons.m)
NUMBER = re.compile(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
SIZES = {'M': 2, 'L': 2, 'T': 2, 'H': 1, 'V': 1, 'C': 6, 'S': 4, 'Q': 4, 'A': 7, 'Z': 0}


def decode(data):
    """The content of an LZFSE stream made of one LZVN or plain block, which is what asset tools write for small documents."""
    kind, raw, packed = struct.unpack_from('<4sII', data)
    if kind == b'bvx-': return data[8:8+raw]
    if kind != b'bvxn': raise ValueError(f'unsupported block {kind}')
    p, out, i, distance = data[12:12+packed], bytearray(), 0, 0
    while p[i] != 6:
        c = p[i]
        if c in (0x0e, 0x16): i += 1; continue
        literal = match = 0
        if 0xa0 <= c <= 0xbf:
            literal, match = c >> 3 & 3, ((c & 7) << 2 | p[i+1] & 3) + 3
            distance = p[i+1] >> 2 | p[i+2] << 6; i += 3
        elif c == 0xe0: literal = p[i+1] + 16; i += 2
        elif 0xe1 <= c <= 0xef: literal = c & 15; i += 1
        elif c == 0xf0: match = p[i+1] + 16; i += 2
        elif c >= 0xf1: match = c & 15; i += 1
        elif 0x70 <= c <= 0x7f or 0xd0 <= c <= 0xdf or c in (0x1e, 0x26, 0x2e, 0x36, 0x3e): raise ValueError('bad code')
        else:
            literal, match = c >> 6, (c >> 3 & 7) + 3
            if c & 7 == 6: i += 1
            elif c & 7 == 7: distance = p[i+1] | p[i+2] << 8; i += 3
            else: distance = (c & 7) << 8 | p[i+1]; i += 2
        out += p[i:i+literal]; i += literal
        if match and not 0 < distance <= len(out): raise ValueError('bad distance')
        for _ in range(match): out.append(out[-distance])
    if len(out) != raw: raise ValueError('wrong length')
    return bytes(out)


def move(path, sx, sy, tx, ty):
    """The path with x' = sx*x + tx and y' = sy*y + ty."""
    out, at, command, first = [], 0, '', True
    def number(flag=False):
        nonlocal at
        while path[at] in ' ,\t\r\n': at += 1
        m = re.compile('[01]').match(path, at) if flag else NUMBER.match(path, at)
        if not m: raise ValueError(f'bad path at {path[at:at+20]!r}')
        at = m.end(); return float(m.group())
    text = lambda v: f'{v:.4f}'.rstrip('0').rstrip('.')
    while True:
        while at < len(path) and path[at] in ' ,\t\r\n': at += 1
        if at == len(path): break
        if path[at].isalpha():
            command = path[at]; at += 1
            if command.upper() not in SIZES: raise ValueError(f'unknown command {command}')
        elif not command or command in 'zZ': raise ValueError('number without a command')
        elif command == 'M': command = 'L'          # further pairs after a move are lines
        elif command == 'm': command = 'l'
        kind, relative = command.upper(), command.islower() and not first
        e, f = (0, 0) if relative else (tx, ty)
        if kind == 'A':
            v = [number(), number(), number(), number(True), number(True), number(), number()]
            v = [v[0]*sx, v[1]*sy, v[2], v[3], v[4], v[5]*sx + e, v[6]*sy + f]
        elif kind == 'H': v = [number()*sx + e]
        elif kind == 'V': v = [number()*sy + f]
        else: v = [number()*sx + e if n % 2 == 0 else number()*sy + f for n in range(SIZES[kind])]
        out.append(('M' if first and kind == 'M' else command) + ' '.join(map(text, v)))
        first = False
    return ''.join(out)


def matrix(text):
    a, b, c, d, e, f = map(float, re.split(r'[\s,]+', text.strip()))
    if b or c or a <= 0 or d <= 0: raise ValueError('unexpected transform')
    return a, d, e, f


def flatten(svg):
    """The document with its transforms applied, or None if it has none."""
    text = svg.decode('utf-8')
    group = re.search(r'<g id="s"\s+transform="matrix\(([^)"]+)\)"', text)
    if not group: return None
    box = re.search(r'viewBox="0 0 ([\d.]+) ([\d.]+)"', text)
    head, body = text[:group.start()], text[group.end():]
    if not box or '<path' in head or 'transform' in head or not set(re.findall(r'<(\w+)', body)) <= {'g', 'path'}:
        raise ValueError('unexpected content')
    a, d, e, f = matrix(group[1])
    f += RAISE * float(box[2])
    def path(m):
        tag, sx, sy, tx, ty = m[0], a, d, e, f
        own = re.search(r'\s+transform="matrix\(([^)"]+)\)"', tag)
        if own:                                     # a path's own transform comes first
            sx, sy, tx, ty = matrix(own[1])
            sx, sy, tx, ty = a*sx, d*sy, a*tx + e, d*ty + f
            tag = tag[:own.start()] + tag[own.end():]
        return re.sub(r'(\sd=")([^"]*)"', lambda m: m[1] + move(m[2], sx, sy, tx, ty) + '"', tag)
    body = re.sub(r'<path\b[^>]*>', path, body)
    if 'transform' in body: raise ValueError('unexpected transform')
    return (head + '<g id="s"' + body).encode('utf-8')


def patch(data):
    """(new file, names, names not looked into): every such symbol gets a new block at the end, and the block table points there."""
    if data[:8] != b'BOMStore': raise ValueError('not an asset catalog')
    table, = struct.unpack_from('>I', data, 16)
    count, = struct.unpack_from('>I', data, table)
    out, names, unread = bytearray(data), [], []
    for i in range(count):
        entry = table + 4 + 8*i
        start, length = struct.unpack_from('>II', data, entry)
        block = data[start:start+length]
        if block[:4] != b'ISTC' or block[24:28] != b' GVS': continue
        tail, size = struct.unpack_from('<I', block, 168)[0] + 184, struct.unpack_from('<I', block, 180)[0]
        if tail + size != length or block[tail:tail+4] != b'DWAR': raise ValueError('unexpected drawing')
        packed, held = struct.unpack_from('<II', block, tail + 4)
        if held + 12 != size or packed not in (0, 1): raise ValueError('unexpected drawing data')
        content = block[tail+12:]
        name = block[40:168].split(b'\0')[0].decode()
        if packed and content[:4] == b'bvx2': unread.append(name); continue        # a large picture, not a symbol
        new = flatten(decode(content) if packed else content)
        if new is None: continue
        if packed: new = b'bvx-' + struct.pack('<I', len(new)) + new + b'bvx$'
        head = bytearray(block[:tail]); struct.pack_into('<I', head, 180, len(new) + 12)
        out += bytes(-len(out) % 16)
        struct.pack_into('>II', out, entry, len(out), len(head) + 12 + len(new))
        out += head + struct.pack('<4sII', b'DWAR', packed, len(new)) + new
        names.append(name)
    return bytes(out), names, unread


def main(paths):
    for path in paths:
        with open(path, 'rb') as f: data = f.read()
        new, names, unread = patch(data)
        if names:
            with open(path, 'wb') as f: f.write(new)
        print(f'flattened {len(names)} drawings of {len(set(names))} symbols, not read: {unread}')


if __name__ == '__main__': main(sys.argv[1:])
