"""Find code that calls/loads an imported symbol: bl <stub> and adrp+ldr <GOT> references.
usage: callers.py <macho> <symbol> [--max 20]"""
import sys, struct
import numpy as np

path, sym = sys.argv[1], sys.argv[2]
mx = int(sys.argv[sys.argv.index('--max') + 1]) if '--max' in sys.argv else 20
b = open(path, 'rb').read()
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
off = 32; segs = []; sects = {}; fix = None
for _ in range(u32(16)):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:
        segname = b[off+8:off+24].split(b'\0')[0].decode()
        va, vs, fo, fs = struct.unpack_from('<QQQQ', b, off+24); segs.append((va, fo, fs))
        ns = u32(off + 64)
        for i in range(ns):
            so = off + 72 + i * 80
            sn = b[so:so+16].split(b'\0')[0].decode()
            sva, ssz = struct.unpack_from('<QQ', b, so + 32); sfo = u32(so + 48)
            sects[(segname, sn)] = (sva, ssz, sfo)
    elif cmd == 0x80000034: fix = struct.unpack_from('<II', b, off+8)
    off += size
fo = fix[0]
_, starts_off, imp_off, sym_off, imp_cnt, _, _ = struct.unpack_from('<IIIIIII', b, fo)
names = [bytes(b[fo+sym_off+(u32(fo+imp_off+i*4) >> 9):]).split(b'\0', 1)[0].decode() for i in range(imp_cnt)]
got = []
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
            if raw >> 63 and names[raw & 0xffffff] == sym: got.append(segva + o - seg_off)
            nx = (raw >> 51) & 0xfff
            if not nx: break
            o += nx*4
print('GOT slots:', [hex(g) for g in got])
tva, tsz, tfo = sects[('__TEXT', '__text')]
ins = np.frombuffer(b, dtype='<u4', count=tsz // 4, offset=tfo)
pcs = tva + np.arange(len(ins), dtype=np.int64) * 4
# stubs that load the GOT
stubs = []
if ('__TEXT', '__stubs') in sects:
    sva, ssz, sfo = sects[('__TEXT', '__stubs')]
    for k in range(0, ssz, 12):
        a, l = struct.unpack_from('<II', b, sfo + k)
        page = ((sva + k) & ~0xfff) + ((((a >> 29) & 3) | (((a >> 5) & 0x7ffff) << 2)) << 12)
        if page >= 1 << 32: page -= 0  # positive only here
        tgt = page + ((l >> 10) & 0xfff) * 8
        if tgt in got: stubs.append(sva + k)
print('stubs:', [hex(s) for s in stubs])
isbl = (ins & 0xFC000000) == 0x94000000
isb = (ins & 0xFC000000) == 0x14000000
imm = (ins & 0x03FFFFFF).astype(np.int64)
imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
tg = pcs + imm * 4
# branch islands that jump to the stub
islands = set(stubs)
for s in stubs:
    islands |= set(pcs[isb & (tg == s)].tolist())
hits = pcs[isbl & np.isin(tg, list(islands))]
print('bl callers:', len(hits))
for h in hits[:mx]: print(hex(int(h)))
# adrp+ldr direct GOT loads
isadrp = (ins & 0x9F000000) == 0x90000000
idx = np.nonzero(isadrp[:-1])[0]
a = ins[idx].astype(np.int64)
immlo = (a >> 29) & 3; immhi = (a >> 5) & 0x7ffff
pimm = (immhi << 2) | immlo
pimm = np.where(pimm & (1 << 20), pimm - (1 << 21), pimm)
page = (pcs[idx] & ~0xfff) + (pimm << 12)
l = ins[idx + 1].astype(np.int64)
isldr = (l & 0xFFC00000) == 0xF9400000
tgt = page + ((l >> 10) & 0xfff) * 8
m = isldr & np.isin(tgt, got)
print('adrp+ldr GOT loads:', int(m.sum()))
for h in pcs[idx[m]][:mx]: print(hex(int(h)))
