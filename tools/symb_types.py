"""Name private SwiftUI functions of a crash through the Swift metadata of the dyld cache: which type's
witness table holds the function (or a caller of it), and which types/strings it refers to. Names only."""
import bisect, glob, mmap, os, struct, sys
import capstone, numpy as np
cache, offsets = sys.argv[1:3]
maps = []
for path in sorted(glob.glob(cache + '*')):
    if path.endswith('.symbols') or os.path.isdir(path): continue
    f = open(path, 'rb'); m = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    if m[:4] != b'dyld': continue
    mo, mc = struct.unpack_from('<II', m, 0x10)
    for i in range(mc):
        a, s, o = struct.unpack_from('<QQQ', m, mo + i * 32)
        maps.append((a, s, o, m))
maps.sort(key=lambda x: x[0]); starts = [x[0] for x in maps]
def rd(a, n):
    k = bisect.bisect_right(starts, a) - 1
    if k < 0: return None
    s, z, o, m = maps[k]
    if a + n > s + z: return None
    return m[o + a - s:o + a - s + n]
def i32(a): b = rd(a, 4); return struct.unpack('<i', b)[0] if b else 0
def u32(a): b = rd(a, 4); return struct.unpack('<I', b)[0] if b else 0
def ptr(a):
    b = rd(a, 8)
    if not b: return 0
    v = struct.unpack('<Q', b)[0]
    if v >> 63: return 0x180000000 + (v & 0xffffffff)
    return v & 0x7ffffffffff
def cstr(a, n=200):
    b = rd(a, n) or rd(a, 16)
    return b.split(b'\0')[0].decode('utf-8', 'replace') if b else ''
def rel(a, ind=False):
    v = i32(a)
    if not v: return 0
    if ind and v & 1: return ptr(a + (v & ~1))
    return a + (v & ~1 if ind else v)
def name(d, depth=0):
    if not d or depth > 8 or not rd(d, 12): return '?'
    kind = u32(d) & 31; parent = rel(d + 4, True)
    if kind in (0, 3, 16, 17, 18):
        n = cstr(rel(d + 8))
        return n if kind == 0 or not parent else name(parent, depth + 1) + '.' + n
    if kind == 1: return name(parent, depth + 1) + '(ext)'
    return name(parent, depth + 1)
class Image:
    def __init__(self, base):
        self.base = base; self.sect = {}; self.fs = []
        n = u32(base + 16); a = base + 32; le = None; fsc = None
        for _ in range(n):
            c, z = u32(a), u32(a + 4)
            if c == 0x19:
                seg = rd(a + 8, 16).split(b'\0')[0].decode(); va, vs, fo, fz = struct.unpack('<QQQQ', rd(a + 24, 32))
                if seg == '__LINKEDIT': le = (va, fo)
                for k in range(u32(a + 64)):
                    q = a + 72 + 80 * k; sn = rd(q, 16).split(b'\0')[0].decode(); sg = rd(q + 16, 16).split(b'\0')[0].decode()
                    self.sect[sg + '.' + sn] = struct.unpack('<QQ', rd(q + 32, 16))
            if c == 0x26: fsc = (u32(a + 8), u32(a + 12))
            a += z
        if le and fsc:
            b = rd(le[0] + fsc[0] - le[1], fsc[1]); v = base; k = 0
            while b and k < len(b):
                r = s = 0
                while True:
                    c = b[k]; k += 1; r |= (c & 127) << s; s += 7
                    if c < 128: break
                if not r: break
                v += r; self.fs.append(v)
    def fn(self, a): k = bisect.bisect_right(self.fs, a) - 1; return self.fs[k] if k >= 0 else 0
    def end(self, f): k = bisect.bisect_right(self.fs, f); return self.fs[k] if k < len(self.fs) else f + 4096
base = {'SwiftUI': 0x18a8bb000, 'AttributeGraph': 0x1aafa3000}
ui = Image(base['SwiftUI']); ag = Image(base['AttributeGraph'])
print('functions', len(ui.fs), len(ag.fs), 'sections', [s for s in ui.sect if 'swift' in s][:20], flush=True)
wit = {}
a, z = ui.sect['__TEXT.__swift5_proto']
for k in range(z // 4):
    c = rel(a + 4 * k)
    if not c: continue
    fl = u32(c + 12); kind = (fl >> 3) & 7; proto = rel(c, True)
    ty = rel(c + 4) if kind == 0 else ptr(rel(c + 4)) if kind == 1 else 0
    w = rel(c + 8)
    if not w: continue
    label = name(ty) + ' : ' + name(proto).split('.')[-1]
    for j in range(1, min(u32(proto + 16) if rd(proto, 20) else 12, 60) + 1):
        f = ptr(w + 8 * j)
        if f: wit.setdefault(f, []).append(f'{label} #{j}')
print('witnesses', len(wit), flush=True)
ta, tz = ui.sect['__TEXT.__text']; code = np.frombuffer(rd(ta, tz), dtype='<u4')
isb = ((code & 0x7c000000) == 0x14000000); pos = np.nonzero(isb)[0]
imm = (code[pos] & 0x3ffffff).astype(np.int64); imm = np.where(imm >= 1 << 25, imm - (1 << 26), imm); tgt = ta + pos * 4 + imm * 4
def callers(f): return sorted({ui.fn(int(ta + 4 * p)) for p in pos[tgt == f]})
def mangled(a):
    out = b''; b = rd(a, 600) or b''; k = 0; r = ''
    while k < len(b) and b[k] and len(r) < 700:
        c = b[k]
        if c in (1, 2) and k + 5 <= len(b):
            t = a + k + 1 + struct.unpack_from('<i', b, k + 1)[0]; r += '<' + name(ptr(t) if c == 2 else t).split('.')[-1] + '>'; k += 5
        elif c < 32: r += f'<{c}>'; k += 5
        else: r += chr(c); k += 1
    return r
md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
def describe(t):
    if not rd(t, 16): return ''
    s = cstr(t, 120)
    if len(s) > 7 and s.isprintable(): return 'str ' + s[:110]
    n = i32(t + 4)
    if -600 < n < 0:
        m = mangled(t + i32(t)); 
        if len(m) > 2 and m.isprintable(): return 'type ' + m[:260]
    if (u32(t) & 31) in (16, 17, 18, 3) and u32(t) & 0xff80 == 0:
        m = name(t)
        if m.startswith('SwiftUI') or '.' in m and m.isprintable(): return 'desc ' + m
    return ''
def refs(im, f):
    page = {}; seen = []; e = min(im.end(f), f + 2400)
    for i in md.disasm(rd(f, e - f), f):
        o = i.op_str.split(', ')
        if i.mnemonic == 'adrp': page[o[0]] = int(o[1][1:], 16)
        elif i.mnemonic == 'add' and len(o) == 3 and o[1] in page and o[2].startswith('#'):
            d = describe(page[o[1]] + int(o[2][1:], 16))
            if d and d not in seen: seen.append(d)
        elif i.mnemonic == 'bl' and o[0].startswith('#'):
            w = wit.get(int(o[0][1:], 16))
            if w and w[0] not in seen: seen.append('calls ' + w[0])
    return seen[:14]
for line in open(offsets):
    image, off = line.split(); off = int(off, 16)
    if image != 'SwiftUI': continue
    f = ui.fn(base[image] + off - 4); r = wit.get(f, [])
    print(f'\n{off:#x} fn {f - base[image]:#x}', 'WITNESS ' + '; '.join(r[:4]) if r else '', f'(+{len(r) - 4} more)' if len(r) > 4 else '')
    if not r:
        up = callers(f)
        for c in up[:6]: print('   called by', hex(c - base[image]), '; '.join(wit.get(c, [])[:3]))
        if len(up) > 6: print('   callers', len(up))
    if not (len(r) > 4): 
        for d in refs(ui, f): print('     ', d)
print('\nfailing check')
f = ag.fn(base['AttributeGraph'] + 0x48f0); page = {}
for i in md.disasm(rd(f, ag.end(f) - f), f):
    o = i.op_str.split(', ')
    if i.mnemonic == 'adrp': page[o[0]] = int(o[1][1:], 16)
    elif i.mnemonic == 'add' and len(o) == 3 and o[1] in page and o[2].startswith('#'):
        s = cstr(page[o[1]] + int(o[2][1:], 16))
        if len(s) > 5 and s.isprintable(): print(hex(i.address - base['AttributeGraph']), s)
