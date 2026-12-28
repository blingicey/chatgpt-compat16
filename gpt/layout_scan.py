"""Offline layout argument audit, thin arm64 only. See LAYOUT.md for inputs.
Uses COVER's sites.json for source attribution; verifies each branch against
the local image and genuine/relocated inventories. Writes no executable data.
"""
from collections import Counter, defaultdict
from pathlib import Path
import csv
import json
import re
import struct
import sys

sys.path.insert(0, 'tools')
from objc_gap import MachO
ROOT = Path('apps/chatgpt342')


def signed(x, bits):
    sign = 1 << (bits-1)
    return (x ^ sign)-sign


def adr(p, w):
    off = signed(((w >> 5 & 524287) << 2) | (w >> 29 & 3), 21)
    return (p & ~4095) + off*4096 if w >> 31 else p+off


def branch(p, w):
    return p + signed(w & 0x3ffffff, 26)*4


def fp(bits):
    return struct.unpack('<d', struct.pack('<Q', bits & 0xffffffffffffffff))[0]


def label(sym):
    if 'AlignmentV' in sym or 'SetV' in sym or 'PlacementV' in sym or 'StyleV' in sym:
        names = re.findall(r'(\d+)([a-zA-Z_][a-zA-Z_]*)', sym)
        if sym.endswith('vgZ') and names:
            return names[-1][1][:int(names[-1][0])]
    return '?'


class Reader:
    def __init__(self, path):
        m = self.image = MachO(str(path))
        self.u = m.u32
        self.stubs = {}
        self.const = []
        for section in ('__literal8', '__const', '__literal16'):
            for a, size, off, _ in m.sects.get(section, ()):
                self.const.append((a-m.base, a-m.base+size))
        for a, size, off, _ in m.sects.get('__stubs', ()):
            for p in range(off, off+size, 12):
                slot = adr(p, self.u(p)) + (self.u(p+4) >> 10 & 4095)*8
                if info := m.binds.get(slot+m.base):
                    self.stubs[p] = info[0]

    def dest(self, p):
        w = self.u(p)
        assert w & 0x7c000000 == 0x14000000, hex(p)
        q = branch(p, w)
        if q not in self.stubs and self.u(q) >> 26 == 5:
            q = branch(q, self.u(q))
        return q

    def sequence(self, begin, end, trace=False):
        r = {}
        mem = {}
        events = []
        def val(k):
            if k == 31:
                return 0
            return r.get(k, '?')
        def load(a, off, fl):
            if isinstance(a, int) and fl and any(s <= a+off <= t-8 for s,t in self.const):
                return fp(self.image.u64(a+off))
            if a != '?':
                return mem.get((a, off), '?')
            return '?'
        def call(q):
            sym = self.stubs.get(q, '')
            if '10EdgeInsetsV4_all' in sym and isinstance(val(32), float):
                events.append(f'inset:{val(32):g}')
            if sym.startswith('_$s7SwiftUI'):
                events.append(sym[11:])
            if '4AxisO3SetV8rawValue' in sym:
                events.append('axisRawValue')
                return
            for j in [*range(18), *range(32,40), *range(48,64)]:
                r.pop(j, None)
            r[0] = label(sym)
            if 'AlignmentV' in sym and '9AlignmentV' in sym:
                r[1] = r[0]

        def visit(start, stop, depth):
            for p in range(start,stop,4):
                w = self.u(p)
                d, n, m = w & 31, w >> 5 & 31, w >> 16 & 31
                before = r.copy() if trace else None
                msg = ''
                if w == 0xd65f03c0:
                    return
                if w & 0x7c000000 == 0x14000000:
                    q = self.dest(p)
                    msg = self.stubs.get(q, hex(q))
                    # Swift's outliner folds short register shuffles into BL helpers.
                    if q not in self.stubs and depth < 2 and self.short(q):
                        visit(q, q+48, depth+1)
                    else:
                        call(q)
                    if w >> 26 == 5 and depth:
                        return
                elif w & 0xfffffc1f in (0xd63f0000,0xd61f0000):
                    call(-1)
                elif w & 0x1f000000 == 0x10000000:
                    r[d] = adr(p,w)
                elif w & 0x7fe0ffe0 == 0x2a0003e0:
                    r[d] = val(m)
                elif w & 0x7f800000 in (0x52800000,0x72800000,0x12800000):
                    sh = (w >> 21 & 3)*16
                    x = (w >> 5 & 65535) << sh
                    if w & 0x60000000 == 0x60000000:
                        r[d] = (val(d) & ~(65535 << sh)) | x if isinstance(val(d),int) else '?'
                    elif w & 0x60000000:
                        r[d] = x
                    else:
                        r[d] = ~x
                elif w & 0x1f000000 == 0x11000000:
                    off = (w >> 10 & 4095) << (12 if w >> 22 & 1 else 0)
                    if w >> 30 & 1:
                        off *= -1
                    a = val(n)
                    if n in (31,29):
                        r[d] = ('stack',n,off)
                    else:
                        r[d] = a+off if isinstance(a,int) else '?'
                elif w & 0xffffffe0 == 0x6f00e400:
                    r[32+d] = 0.0
                elif w & 0x7fe0fc00 in (0x2a000000,0x0a000000):
                    a,b = val(n),val(m)
                    bits = {'horizontal':1,'vertical':2,'horizontal+vertical':3}
                    if a in bits or b in bits:
                        l,h = bits.get(a,a),bits.get(b,b)
                        if l in range(4) and h in range(4):
                            r[d] = {0:0,1:'horizontal',2:'vertical',3:'horizontal+vertical'}[
                                l|h if w & 0x20000000 else l&h]
                        else:
                            r[d] = '?'
                    else:
                        r[d] = '?'
                elif w & 0xffe0fc00 == 0x4ea01c00:
                    r[d+32] = val(n+32) if m == n else '?'
                elif w & 0xfffffc00 == 0x9e670000:
                    r[d+32] = fp(val(n)) if isinstance(val(n),int) else '?'
                elif w & 0xfffffc00 == 0x9e660000:
                    r[d] = val(n+32)
                elif w & 0xffe01fe0 == 0x1e601000:
                    b = (w >> 13 & 255)
                    r[32+d] = (-1 if b & 128 else 1)*(1+(b&15)/16)*2.0**((((b>>4)&7)^4)-3)
                elif w & 0x3b000000 in (0x39000000,0x38000000):
                    fl = bool(w & (1 << 26))
                    dest = d+32*fl
                    a = ('stack',n,0) if n in (29,31) else val(n)
                    off = (w >> 10 & 4095) << (w >> 30) if w & (1<<24) else signed(w >> 12 & 511,9)
                    if w & (1<<22):
                        r[dest] = load(a, off, fl) if not w & (1<<21) or w & (1<<24) else '?'
                    elif w & (1<<23):
                        r[dest] = '?'
                    elif a != '?':
                        mem[a,off] = val(dest)
                elif w & 0x3a000000 == 0x28000000:
                    fl = bool(w & (1<<26))
                    a = ('stack',n,0) if n in (29,31) else val(n)
                    size = 4 << (w >> (30 if fl else 31) & 1)
                    for j,reg in enumerate((d,w >> 10 & 31)):
                        off = (signed(w >> 15 & 127,7)+j)*size
                        if w & (1 << 22):
                            r[reg+32*fl] = load(a,off,fl)
                        elif a != '?':
                            mem[a,off] = val(reg+32*fl)
                elif w & 0x7f800000 == 0x12000000 and (w >> 10 & 63) == 0:
                    r[d] = val(n)&1 if isinstance(val(n),int) else '?'
                elif w & 0x1c000000 == 0x14000000 or w == 0xd503201f:
                    pass
                elif w & 0x0e000000 == 0xe000000:
                    r[32+d] = '?'
                else:
                    r[d] = '?'
                if trace:
                    changes = {('d'+str(i-32) if i>=32 else 'x'+str(i)):v for i,v in r.items()
                               if v != before.get(i,'?')}
                    if changes or msg:
                        print(' '*depth,hex(p),msg,changes)
        visit(begin,end,0)
        return [val(i) for i in range(64)], events

    def short(self,q):
        for p in range(q,q+48,4):
            w = self.u(p)
            if w == 0xd65f03c0:
                return True
            if w & 0x7c000000 == 0x14000000:
                return w>>26 == 5 and self.dest(p) in self.stubs
            if w & 0x1c000000 == 0x14000000 or w & 0xfffffc1f == 0xd63f0000:
                return False
        return False


# Conditional moves, captures and short local closures checked at the
# indicated PCs in 342. Neither an SDK default nor a guessed screen size.
SPECIAL = {
    0x343bbb8:'edges=top; nil if Array.count > 1 else 16; scrollContent',
    0x343d108:'edges=horizontal; x21 or result(6f1738) per flag; scrollContent',
    0x24c5cf8:'container; edges=horizontal or [] (tbz 24c5cb4); alignment=nil',
    0x3cec700:'container; edges=[self + offset(metadata+36)]; alignment=nil',
    0x29e4664:'mode~inline via 282ee14,282fc30',
    0x2f6d578:'mode~inline via 2f441e8,2f44420',
    0x150b244:'mode forwarded at 149aab8,14cfaec,14d95a0',
    0x259d69c:'mode forwarded in x26 at 24ca264,24ca420,24ca5dc',
    0xb78dd4:'paging, H ScrollView, id, indicators hidden, bounce basedOnSize H',
    0x1eb8e58:'paging after clip; conditional leading/trailing initialOffset',
    0x1ec1394:'paging after bounce basedOnSize H; id center',
    0x1ecdbdc:'paging after bounce basedOnSize H; position center',
    0x6ceadec:'viewAligned; always if w0 & 1 at 6cead54 else automatic',
    0x6ceaec4:'id; leading if w0 & 1 at 6ceae60 else center',
    0x3a2f22c:'position; top if w8 != 0 at 3a2f1d4 else center',
    0xb78e90:'id; anchor=nil; paging H',
    0x1eb8f68:'id; center',
    0x1ec142c:'id; center',
    0x1ecdcac:'position; center',
    0xb798b4:'true; LazyHStack(center)',

    0xcaef4:'edges=bottom',
    0x2063460:'edges=all at 1e76d90,1e76f5c,1e77050 via 205df54',
    0x28f1f28:'edges=top or []',
    0x92e49b8:'edges=argument x0',
    0x434f3c:'edges=top; 12 at 37b73c, 16 at 37c754; scrollContent',
    0x5fd3728:'edges=horizontal or []; 20; scrollContent',
    0x27fc238:'grouped form; compact',
    0x2c254f4:'grouped form; custom(24) or default',
    0x3cec39c:'plain list; custom(0)',
    0x878b104:'custom(0)',
    0x878b35c:'custom(0)',
    0x878bae0:'custom(dynamic)',

    0xb9aac8:'dynamic [fp-204]',
    0x1d9dd94:'dynamic byte [x19+9]',
    0x1ecd3bc:'result(1e253a0) & 1',
    0x1eced54:'result(1e253a0) & 1',
    0x206a978:'forward; true at 1ebb0b4,1ee9054,1f31e30',
    0x23a31d0:'w19 & 1',
    0x48b216c:'w20 & 1',
    0x4c0144c:'forward; true at 4811e9c,4941b50; w20 & 1 at 4a166d4; w22 & 1 at 4a16f38',
    0x4e656ec:'dynamic [x19+520]',
    0x92ad290:'indexed byte == 2',
    0x1bfbe8c:'V; alignment from self+16/+24',
    0x2b0c798:'H+V; top (union 2b0c700..74c)',
    0x30c69b8:'V or []; top (tbz 30c697c)',
    0x31b2074:'V or []; top (b.hi 31b201c)',
    0x15fdb1c:'V or []; top (join 15fdaec)',
    0x4d9fa1c:'V; center; max(0,L-capture) [4e31f94 -> 4e1e38c]',
    0x2c24910:'custom + presentationDetents',
    0x54c66b0:'form.fitted(horizontal:false,vertical:true)',
    0x9582990:'removed = w19 & 1',
    0x95970a4:'hidden = w23 & 1; edges from stack',
    0x9597298:'style = x25; edges = x24',
    0x4d45908:'bottom (raw 1); center; spacing=nil',
    0x9595f10:'edge=x25; alignment from stack; spacing=x22/x24',
}
# Indirect CGFloat? lengths in 342. Locations refer to the register at
# the load / conversion, not necessarily to its value at the final BL.
# Numeric preconditions and the two geometry constants were checked at
# the originating instructions (including Swift's outlined shuffles).
LENGTH_INPUTS = {
    0xd77670: '[x24+16] at d7763c',
    0x1435170: '[fp-224]+16 at 1435134',
    0x15fd9f0: '[x8+8]+16 at 15fd9b0',
    0x16e75ec: 'result(16e7db0): 0 or result(16e8534)+optional result(16e8570)',
    0x16e7664: 'result(16e7db0): 0 or result(16e8534)+optional result(16e8570)',
    0x1ca26e0: '[x22+112] at 1ca26ac',
    0x1ca274c: 'd14+[x22+fieldOffset] at 1ca2718',
    0x1d9d49c: '16 or result(6f1738) per flag',
    0x1f2fed8: '[fp-144] at 1f2fe8c',
    0x26c98f4: '[x20+fieldOffset] at 26c98c0',
    0x287e6bc: '0 or nil (flag at 287e524)',
    0x28a0ea4: '16 or 0 with optional flag at 28a0e88',
    0x28dc7b0: '16 or 0 with optional flag at 28dc794',
    0x28dc864: '24 or 0 per flag from 29e15a4',
    0x2ab6674: 'max(0,(GeometryProxy.width-220)/2) at 2ab6608..628',
    0x2e4d390: '0 or 8 at 2e4d35c',
    0x4941a7c: 'max(0,(GeometryProxy.width-48)/2) at 4941a18..a2c',
    0x51f24e8: '[fp-96] at 51f24b4',
    0x52cdc04: '[x22+56] or nil when zero at 52cdba4..bb4',
    0x5495674: 'result(5495b74) including 0 or [x20+48]',
    0x6bdf504: '[x20+16] at 6bdf4b8',
    0x7710e14: '16 or result(6f1738) per flag',
    0x7cc5534: '[x22+8]/2 via 49d430',
    0x92d5a30: '16 or x21 at 92d59bc',
    0x92f7d10: '21 or 24 at 92f7c9c',
    0x9322960: 'result(9322dc8) including 0',
    0x958490c: 'result(7c2bdd0) at 95848a8',
    0x958496c: 'result(7c2bdd0) at 958492c',
}
XPLAT_LENGTH_INPUTS = {
    0x9d6e4: '[x28+8] at 9d6a0',
    0x9d77c: '[x28+8]+[x28+16] at 9d724',
}

CLOSURES = {
    0x307c930:'min(L,ScaledMetric)',
    0x3c680c4:'min(max(L-16,44),capture)',
    0x4e1e38c:'max(0,L-capture)',
    0x4e31f94:'max(0,L-capture)',
    0x57afc80:'0.4L',
    0x6554ad4:'0.7L',
    0x7dc7624:'L * result(55f8e74)',
}


def length(v, flag):
    if flag == 1:
        return 'nil'
    if not isinstance(v, (int,float)) or flag != 0:
        return '?'
    num = fp(v) if isinstance(v,int) else v
    return f'{num:g}' if num == 0 or 0.0001 < abs(num) < 1e5 else '?'


# EdgeInsets components in declaration order (top, leading, bottom, trailing).
# For SafeAreaPadding the Optional is indirect. Trace _all through short
# helpers as well as direct calls. Do not substitute zero for Optional.none.
SAFE_INPUTS = {
    0x13c803c: 'incoming d0..d3 copied at 13c7fd8..7fe4',
    0x1479b0c: 'all(result(147a920))',
    0x14dab6c: 'all([fp-160]+39) at 14dab3c..48',
    0x2063460: 'forwarded at [fp-128]',
    0x2283818: 'all(d8 or d0 at 22837e0)',
    0x28f1f28: 'nil (flag at 28f1f14)',
    0x504f138: 'all([x25+24]+40) at 504f100..10c',
    0x5512524: 'all(result(55127e4))',
    0x5e100ec: '0,0,0,0 if w23==0 else x26,x27,x22,x28 at 5e100a8..bc',
    0x5edb7f8: 'nil (flag at 5edb7e4)',
    0x63f8554: 'result(63f8e30) copied through 233870 and 650f54c',
    0x6408c90: 'result(640a3e8) copied through 233870 and 650f54c',
    0x65be0c0: 'all(d1 at 59923c4 via 65be07c)',
    0x65be10c: 'all([x1+8] at 5995e90 via 65be0d4)',
    0x6ceae44: '0,d0,0,d1 from 6cec800 at 6ceae10',
    0x876dd1c: 'all(result(876df24))',
    0x92ba278: 'optional [fp-152] after 933ae70 at 92ba23c',
    0x92e49b8: 'nil or all(x26) at 92e4980..99c',
}
CONTENT_INSETS = {
    0x9b7728: '0,16,0,16 or [fp-176..-152] at 9b76b4..c4 or 0,x0,0,x0 at 9b76cc..d8',
    0x16e8d30: '[x19+680,+688,+696,+704] at 16e8ce4..cf0',
    0x23df5dc: 'GeometryProxy.safeAreaInsets at 23df588 via 233870 and 235630',
    0x92ba36c: 'd11,d10,d9,d8 from sp+128/+16 or fp-152/-136 at 92ba2e4..2f4',
    0x92ba500: '0,base+result(93f5300),0,base+result(93f7d1c) at 92ba490..4a8',
    0x955a1b8: '[x8+0,+8,+16,+24] at 955a194..198 via 235630',
}


def safe_insets(m, p, events):
    if p in SAFE_INPUTS:
        return SAFE_INPUTS[p]
    if p in (0x197b75c,0x197b7a8):
        addr,reg = (0x197b724,1) if p==0x197b75c else (0x197b770,3)
        assert m.u(addr) == (0x1e614000 | (reg<<5) | 8)  # fneg d8, dN
        assert m.dest(p-28) == 0x283030 and '10EdgeInsetsV4_all' in m.stubs[m.dest(0x283034)]
        return f'all(-result(c8ed3c).d{reg}) at {addr:x}'
    if p==0x2689b88:
        # Load a pair of doubles, then fmov v1.2d, #20 and store q0,q1.
        w = m.u(0x2689b6c)
        assert w & 0xffc003ff == 0x3dc00100
        loc = adr(0x2689b68,m.u(0x2689b68)) + 16*(w>>10 & 4095)
        pair = [fp(m.image.u64(loc+j)) for j in (0,8)]
        assert pair==[32,20] and m.u(0x2689b70)==0x6f01f681
        return '32,20,20,20 at 2689b6c..74'
    if p==0xcaef4:
        value = m.sequence(0xcaecc,0xcaed4)[0][32]
    else:
        entries = [v[6:] for v in events if v.startswith('inset:')]
        assert entries, hex(p)
        value = float(entries[-1])
    return f'all({value:g})'


# Four B tails accept the axis through different registers. Keep their
# callers separate even when two use the same behavior and the same axis.
BOUNCE_TAILS = {
    0x206a770: (1, (0x1ec1340,0x1ecc98c,0x1ecdb48)),
    0x3ca9988: (20, (0x395ccf4,0x39f4910)),
    0x4beb8b8: (26, (0x47f733c,0x487aae4,0x48eeba8)),
    0x4bfa728: (1, (0x494ae28,0x4a16740,0x4a16ebc)),
}


def bounce_axis(m, begin, end, axis):
    if axis != '?':
        return axis
    for pc in range(max(begin,end-52),end,4):
        w = m.u(pc)
        if w>>26 == 0b100101 and branch(pc,w)==0x5101c0:
            assert m.u(pc+4) & 0x7fffffff == 0x2a0003e1  # mov w1,w0 or x1,x0
            return m.sequence(0x5101c0,0x510200)[0][0]
    return '?'


def bounce_tail(m, start, p):
    reg, callers = BOUNCE_TAILS[p]
    values = []
    for pc in callers:
        assert branch(pc,m.u(pc)) == start
        regs, events = m.sequence(pc-144,pc)
        value = bounce_axis(m,pc-144,pc,regs[reg])
        assert value in ('horizontal','vertical'), hex(pc)
        assert any('20ScrollBounceBehaviorV11basedOnSize' in e for e in events), hex(pc)
        values.append(f'{value}@{pc:x}')
    return f'forward x{reg}; '+', '.join(values)+'; policy~basedOnSize'


def decode(m, tag, p, start, target, sym):
    if tag == 'CGF' and target == 'SafeAreaPaddingModifier' and '5edges6insets' in sym:
        r,events = m.sequence(start,p)
        edges = SPECIAL[p].split(';')[0] if p in SPECIAL else 'edges='+str(r[0])
        return edges+'; '+safe_insets(m,p,events)
    if tag == 'CGF' and p in SPECIAL:
        return SPECIAL[p]
    if sym.endswith(('VMa','OMa')):
        return 'metadata'
    if not re.search(r'containerRelativeFrame|contentMargins|scrollClipDisabled|safeAreaBar|'
                     r'GlassEffectContainer|SafeAreaPadding|presentationSizing|presentationCornerRadius|'
                     r'listSectionSpacing|toolbarTitleDisplayMode|toolbarVisibility|toolbarBackgroundVisibility|'
                     r'defaultScrollAnchor|scrollTargetLayout|scrollBounceBehavior|labelsVisibility|scrollPosition|scrollTargetBehavior|'
                     r'GeometryProxyVAAE14contentMargins|ViewThatFits|scrollIndicatorsFlash',sym):
        return ''
    r,events = m.sequence(start,p)
    def name(v):
        return v if isinstance(v,str) and v else '?'
    def last(prefix):
        options = [x[len(prefix):] for x in events if x.startswith(prefix) and x.endswith('vgZ')]
        if not options:
            return '?'
        token = options[-1]
        if token.startswith('06scrollC0'):
            return 'scrollContent'
        return re.sub(r'^\d+|A[C-Z]vgZ$', '',token)
    if 'containerRelativeFrame' in sym:
        assert r[0] in ('horizontal','vertical'), hex(p)
        axis = 'H' if r[0]=='horizontal' else 'V'
        if 'count' in sym:
            cnt = 'count=[x24+8]; span=1; spacing=[x24+16]' if p==0x23d5f30 else (
                f'count={r[1]}; span={r[2]}; spacing={r[32]}')
            return f'{axis}; {name(r[3])}; {cnt}'
        descr = f'{axis}; {name(r[1])}'
        if '_Qr' in sym and 'CGFloat' in sym:
            q = r[3]
            descr += f'; {CLOSURES[q]} [{q:x}]'
        return descr
    if re.search('scrollClipDisabled|scrollTargetLayout|scrollIndicatorsFlash',sym):
        return {1:'true',0:'false'}.get(r[0],'?')
    if 'contentMargins3for5edges9alignment' in sym:
        alignment = 'nil' if r[4]==1 else '?'
        return f'container; edges={name(r[1])}; alignment={alignment}'
    if 'GeometryProxyVAAE14contentMargins' in sym:
        return f'edges={name(r[1])}'
    if 'contentMargins' in sym:
        edge = name(r[0])
        value = length(r[1],r[2]) if 'CGFloatVSg' in sym else ','.join(length(x,0) for x in r[32:36])
        if tag == 'CGF' and p in CONTENT_INSETS:
            value = CONTENT_INSETS[p]
            if p==0x16e8d30:
                edge = '[fp-238]'
        if target == 'View.contentMargins.length' and value == '?':
            value = (LENGTH_INPUTS if tag == 'CGF' else XPLAT_LENGTH_INPUTS).get(p, '?')
        return f'edges={edge}; {value}; {last("22ContentMarginPlacementV")}'
    if 'SafeAreaPadding' in sym:
        return f'edges={name(r[0])}; insets indirect'
    if 'GlassEffectContainer' in sym:
        return 'spacing='+length(r[0],r[1])
    if 'presentationCornerRadius' in sym:
        return 'radius='+length(r[0],r[1])
    if 'presentationSizing' in sym:
        s = [t for t in events if 'PresentationSizingP' in t]
        return next((k for k in ['fitted','page','form'] if s and k in s[-1]),'?')
    if 'listSectionSpacing' in sym:
        return '/'.join(dict.fromkeys(re.search('SpacingV[0-9]+(default|compact|custom)',s)[1] for s in events
                        if re.search('ListSectionSpacingV[0-9]+[a-z]',s))) or '?'
    if 'toolbarTitleDisplayMode' in sym:
        return 'mode~'+last('23ToolbarTitleDisplayModeV')
    if 'scrollPosition' in sym:
        kind = 'id' if target.endswith('.id') else 'position'
        if r[3] == 1:
            return kind+'; anchor=nil'
        return kind+'; anchor~'+last('9UnitPointV')
    if 'scrollTargetBehavior' in sym:
        if p == 0x63e8408:
            assert branch(0x61e9e04,m.u(0x61e9e04)) == start
            assert '26PagingScrollTargetBehaviorV' in m.stubs[m.dest(0x61e9dd8)]
            return 'forwarded; paging H at 61e9e04 after 61e9dd8'
        assert any('31ViewAlignedScrollTargetBehaviorV05limitG0' in s for s in events)
        return 'viewAligned; limit~'+last('31ViewAlignedScrollTargetBehaviorV05LimitG0V')
    if 'defaultScrollAnchor' in sym:
        return f'getter~{last("9UnitPointV")}; role~{last("16ScrollAnchorRoleV")}'
    if 'scrollBounceBehavior' in sym:
        if tag == 'CGF' and p in BOUNCE_TAILS:
            return bounce_tail(m,start,p)
        axis = 'axes='+name(bounce_axis(m,start,p,r[1]) if tag=='CGF' else r[1])
        return f'{axis}; policy~{last("20ScrollBounceBehaviorV")}'
    if 'ViewThatFits' in sym:
        return 'axes='+name(r[0])
    if 'Visibility' in sym:
        return 'raw='+str(r[0] if r[0] in (0,1,2) else '?')+'; bar~'+last('16ToolbarPlacementV')
    return '?'


def table(path):
    with path.open(encoding='utf8',newline='') as f:
        return list(csv.DictReader(f,delimiter='\t'))


def scan(app,cover,sites,out):
    imports = table(cover/'cover_imports.tsv')
    lookup = {(row['image'],row['symbol']):row for row in imports}
    expected = Counter((r['target'],r['image'],int(r['call'],16),r['symbol'])
                       for r in table(cover/'cover_calls.tsv'))
    sites = json.loads(sites.read_text(encoding='utf8'))
    rows,summary = [],defaultdict(list)
    paths = re.search('BINARIES="(.*)"',(ROOT/'app.env').read_text())[1].split()
    for pair in paths:
        tag,file = pair.split('=')
        m = Reader(app/file)
        wanted = {l.split('\t')[-1] for kind in ('genuine','relocated')
                  for l in (ROOT/'data'/f'{kind}_{tag}.tsv').read_text().splitlines() if l}
        native = {s for s in m.stubs.values() if '12ViewThatFitsV' in s}
        print(tag,'native ViewThatFits stubs',len(native))
        if tag=='CGF':
            # This is a native system control, not an extra compatibility
            # target. Verify the constructor and the shared branch island.
            for pc in (0x1be8124,0x39701d4,0x4e52b0c,0x5f24620,0x6dc4928,
                       0x7ce4364,0x95973d0,0x16507f0,0x18f317c):
                assert '12ViewThatFitsV2in7content' in m.stubs[m.dest(pc)]
        for (image,sym),entry in lookup.items():
            if image != tag:
                continue
            assert sym in wanted, (tag,sym)
            target = entry['target']
            refs = sites[tag][sym]
            calls = refs.get('call',())
            assert len(calls)==int(entry['calls']), (tag,target)
            if target=='NULL':
                target = 'NULL.'+sym.split('SwiftUI')[-1].split('Qr')[0][:75]
            summary[target].append(entry)
            for pc,owner,start in calls:
                assert m.stubs.get(m.dest(pc))==sym,(tag,hex(pc))
                args = decode(m,tag,pc,start,target,sym)
                if entry['binding']!='NULL':
                    expected[entry['target'],tag,pc,sym]-=1
                rows.append([target,tag,f'{pc:x}',f'{start:x}',args,owner])
        del m
    assert not any(expected.values())
    print('All direct branches verified:',len(rows),'grouped',sum(not r[0].startswith('NULL.') for r in rows))
    with (out/'layout_calls.tsv').open('w',encoding='utf8',newline='') as f:
        w = csv.writer(f,delimiter='\t',lineterminator='\n')
        w.writerow(['target','image','call','function','arguments','candidate'])
        w.writerows(sorted(rows,key=lambda r:(r[0],r[1],int(r[2],16))))
    return summary,rows


if __name__=='__main__':
    scan(*map(Path,sys.argv[1:]))
