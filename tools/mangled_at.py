"""Decode a Swift mangled-name string in a Mach-O at a vmaddr, resolving symbolic references
(\x01 direct rel32 -> local context descriptor, \x02 indirect rel32 -> GOT import name).
usage: mangled_at.py <macho> <vmaddr_hex> [...]"""
import sys, struct
sys.argv += []
path = sys.argv[1]
b = open(path, 'rb').read()
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
off = 32; segs = []; fix = None
for _ in range(u32(16)):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:
        va, vs, fo, fs = struct.unpack_from('<QQQQ', b, off+24); segs.append((va, fo, fs, b[off+8:off+24].split(b'\0')[0]))
    elif cmd == 0x80000034: fix = struct.unpack_from('<II', b, off+8)
    off += size
def va2off(va):
    for v, fo, fs, _ in segs:
        if v <= va < v + fs: return fo + va - v
fo = fix[0]
_, starts_off, imp_off, sym_off, imp_cnt, _, _ = struct.unpack_from('<IIIIIII', b, fo)
names = [bytes(b[fo+sym_off+(u32(fo+imp_off+i*4) >> 9):]).split(b'\0', 1)[0].decode() for i in range(imp_cnt)]
binds = {}
for si in range(u32(fo + starts_off)):
    so = u32(fo + starts_off + 4 + si*4)
    if not so: continue
    base = fo + starts_off + so
    _, ps_, _ = struct.unpack_from('<IHH', b, base)
    seg_off = struct.unpack_from('<Q', b, base+8)[0]; pc = struct.unpack_from('<H', b, base+20)[0]
    segva = next(s[0] for s in segs if s[1] == seg_off)
    for p in range(pc):
        st = struct.unpack_from('<H', b, base+22+p*2)[0]
        if st == 0xffff: continue
        o = seg_off + p*ps_ + st
        while True:
            raw = struct.unpack_from('<Q', b, o)[0]
            if raw >> 63: binds[segva + o - seg_off] = names[raw & 0xffffff]
            nx = (raw >> 51) & 0xfff
            if not nx: break
            o += nx*4
for a in sys.argv[2:]:
    va = int(a, 16); o = va2off(va); out = []
    while True:
        c = b[o]
        if c == 0: break
        if 1 <= c <= 0x17:
            rel = struct.unpack_from('<i', b, o+1)[0]; tgt = va + (o - va2off(va)) + 1 + rel
            if c == 2: out.append(f'<GOT:{binds.get(tgt, hex(tgt))}>')
            else: out.append(f'<local:0x{tgt:x}>')
            o += 5
        elif 0x18 <= c <= 0x1f:
            out.append(f'<abs{c}>'); o += 9
        else:
            out.append(chr(c)); o += 1
    print(hex(va), ''.join(out))
