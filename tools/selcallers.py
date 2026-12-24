"""Find `bl` callers of objc_msgSend stubs for selectors. usage: selcallers.py <macho> <selector>..."""
import sys, struct, numpy as np
b = open(sys.argv[1], 'rb').read(); want = set(sys.argv[2:])
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
off = 32; S = {}; segs = []
for _ in range(u32(16)):
    c, s = struct.unpack_from('<II', b, off)
    if c == 0x19:
        segs.append(struct.unpack_from('<QQQQ', b, off + 24))
        for i in range(u32(off + 64)):
            o = off + 72 + i * 80; S[b[o:o+16].split(b'\0')[0].decode()] = (*struct.unpack_from('<QQ', b, o + 32), u32(o + 48))
    off += s
def v2o(a):
    for va, vs, fo, fs in segs:
        if va <= a < va + fs: return fo + a - va
va, sz, fo = S['__objc_stubs']; stubs = {}
for o in range(0, sz, 32):
    a, l = u32(fo + o), u32(fo + o + 4)
    pg = (((a >> 5) & 0x7ffff) << 2 | (a >> 29) & 3); pg -= (1 << 21) if pg >> 20 else 0
    ref = ((va + o) & ~0xfff) + (pg << 12) + ((l >> 10) & 0xfff) * 8
    q = v2o(ref)
    if q is None: continue
    n = v2o(struct.unpack_from('<Q', b, q)[0] & 0xffffffff)
    if n is None: continue
    nm = b[n:b.index(b'\0', n)].decode('latin1')
    if nm in want: stubs[va + o] = nm
va, sz, fo = S['__text']; w = np.frombuffer(b, '<u4', sz // 4, fo)
i = np.nonzero((w >> 26) == 0x25)[0]; im = (w[i] & 0x3ffffff).astype(np.int64); im[im >= 1 << 25] -= 1 << 26
t = va + i * 4 + im * 4
for st, nm in sorted(stubs.items(), key=lambda x: x[1]): print(nm, [hex(va + int(x) * 4) for x in i[t == st]][:30])
