"""Independent direct branch count and supplemental layout inputs for 342."""
from bisect import bisect_right
from collections import defaultdict
import csv
import json
from pathlib import Path
import re
import sys

import numpy as np
from layout_scan import ROOT, Reader, adr, branch, table


def functions(m):
    # LC_FUNCTION_STARTS uses cumulative offsets from __TEXT.
    p = 32
    for _ in range(m.u(16)):
        if m.u(p) == 0x26:
            a, n = m.u(p+8), m.u(p+12)
            pc = shift = 0
            b = m.image.b
            starts = []
            for byte in b[a:a+n]:
                if not shift and not byte:
                    break
                pc += (byte & 127) << shift
                if byte & 128:
                    shift += 7
                else:
                    starts.append(pc)
                    shift = 0
            return starts
        p += m.u(p+4)
    raise ValueError('no function start table')


def direct(m, starts):
    x = np.frombuffer(m.image.b, '<u4', len(m.image.b)//4)
    startset = set(starts)
    result = defaultdict(list)
    stubs = np.array(list(m.stubs), dtype=np.int64)//4
    skipped = set()
    for a, size, off, _ in m.image.sects.get('__text', []):
        assert a-m.image.base == off and not off%4
        words = x[off//4:(off+size)//4]
        pcs = np.flatnonzero((words & 0x7c000000) == 0x14000000)+off//4
        q = pcs+((x[pcs]<<6).view('<i4')>>6)
        hit = np.isin(q, stubs)
        # One-instruction functions are shared tails. Report callers at their
        # actual locations. Keep a separate count of the tails not counted.
        tails = {p: d for p,d in zip(pcs[hit].tolist(), q[hit].tolist())
                 if x[p]>>26 == 5 and p*4 in startset and p*4+4 in startset}
        for p,d in zip(pcs[hit].tolist(), q[hit].tolist()):
            if p in tails:
                skipped.add(p*4)
            else:
                result[m.stubs[d*4]].append(p*4)
        if tails:
            hit = np.isin(q, np.array(list(tails)))
            for p,d in zip(pcs[hit].tolist(), q[hit].tolist()):
                result[m.stubs[tails[d]*4]].append(p*4)
    return result, skipped


# Direct branches or Swift closure references, from a 342 relative-frame
# function out towards a container constructor. A constructor in the same
# function without an intervening closure is deliberately not a parent.
FRAME_PATHS = [
    (0xb79a7c, (0xc191fc,0xb79948,0xc19028,0xb79868), 0xb7988c, '10LazyHStackV'),
    (0xb79a7c, (0xc191fc,0xb79948,0xc19028,0xb79868,0xc188c8,0xb78d4c), 0xb78d68, '10ScrollViewV'),
    (0x61eb0a8, (0x63d7f68,0x61eadc0,0x63d7d1c,0x61eaa10), 0x61eaa34, '10LazyHStackV'),
    (0x4d9fa1c, (0x4e1e460,0x4d9ee70), 0x4d9ee90, '10LazyVStackV'),
    (0x4d9fe58, (0x4d9fb38,0x4e1e460,0x4d9ee70), 0x4d9ee90, '10LazyVStackV'),
    (0x30c69b8, (0x32281ac,0x30c6398), 0x30c63b4, '10ScrollViewV'),
    (0x31b2074, (0x321aab4,0x31b17b4), 0x31b17d0, '10ScrollViewV'),
    (0x1bfbe8c, (0x1bfbbac,0x1c2eed0,0x1bfb928), 0x1bfb944, '10ScrollViewV'),
    (0x23d5f30, (0x243afa4,0x23d5a74), 0x23d5a8c, '6ZStackV'),
    (0x655fcd4, (0x655fb90,0x6554974,0x655f89c,0x655f84c,0x65543e0), 0x6554404, '10ScrollViewV'),
    (0x2f8e34c, (0x307c7cc,0x2f8e150,0x307c74c,0x2f8df94), 0x2f8dfb4, '5GroupV'),
    (0x2f8e34c, (0x307c7cc,0x2f8e150,0x307c74c,0x2f8df94,0x307c6dc,0x2f8dd34), 0x2f8dd50, '10ScrollViewV'),
]


def verify_frame_paths(m, starts):
    def entry(p):
        return starts[bisect_right(starts,p)-1]
    for child,path,parent,kind in FRAME_PATHS:
        assert 'containerRelativeFrame' in m.stubs[m.dest(child)]
        current = entry(child)
        for pc in path:
            w = m.u(pc)
            if w & 0x7c000000 == 0x14000000:
                ref = branch(pc,w)
            else:
                assert w & 0x1f000000 == 0x10000000, hex(pc)
                ref = adr(pc,w)
                if w >> 31:
                    add = m.u(pc+4)
                    assert add & 0xffc00000 == 0x91000000 and (add>>5 & 31) == (w & 31)
                    ref += add>>10 & 4095
            assert ref == current, (hex(pc),hex(ref),hex(current))
            current = entry(pc)
        assert current == entry(parent) and path[-1] < parent
        # The shelf goes through a shared ScrollView initializer.
        if parent == 0x2f8dd50:
            assert entry(0x5101bc) == branch(parent,m.u(parent))
            parent = 0x5101bc
        name = m.stubs[m.dest(parent)]
        assert kind in name and name.endswith('fC'), (hex(parent),kind)
    print('verified frame-to-container paths',len(FRAME_PATHS))


def inspect(app, cover, sites):
    refs = json.loads(sites.read_text(encoding='utf8'))
    entries = table(cover/'cover_imports.tsv')
    paths = re.search('BINARIES="(.*)"',(ROOT/'app.env').read_text())[1].split()
    for pair in paths:
        tag, file = pair.split('=')
        m = Reader(app/file)
        starts = functions(m)
        if tag == 'CGF':
            verify_frame_paths(m, starts)
        actual, skipped = direct(m, starts)
        grouping = {e['symbol'] for e in entries if e['image']==tag}
        counts = sum(len(actual[s]) for s in grouping)
        tails = sum(m.stubs[m.dest(p)] in grouping for p in skipped)
        print(tag, 'verified branches', counts, 'shared tails', tails)
        for sym in grouping:
            before = [p for p,*_ in refs[tag][sym].get('call', ())]
            assert sorted(actual[sym])==sorted(before), (tag,sym,len(before),len(actual[sym]))
        yield tag, m, starts, actual, grouping
        del m

# These values/tokens are consumed by views but are not additional COVER
# render targets. Anchor each result to a checked declaration or weak import.
INPUTS = [
    ('13GeometryProxyV5frame2in','GeometryProxy.frame','CoordinateSpaces.swift','func frame<'),
    ('13GeometryProxyV6bounds2of','GeometryProxy.bounds','CoordinateSpaces.swift','func bounds('),
    ('CoordinateSpaceProtocolP.*10scrollView','CoordinateSpace.scrollView','CoordinateSpaces.swift','static var scrollView:'),
    ('14ScrollGeometryV.*vg$','ScrollGeometry','Scroll.swift','struct CCScrollGeometry:'),
    ('18ListSectionSpacingV.*(vgZ|VFZ)$','ListSectionSpacing','Misc17.swift','struct CCListSectionSpacing:'),
    ('22ContentMarginPlacementV.*vgZ$','ContentMarginPlacement','Scroll.swift','struct CCContentMarginPlacement {'),
    ('22FormPresentationSizingV12proposed','Form.proposedSize','Misc17.swift','struct CCFormPresentationSizing:'),
    ('9TextProxyV12sizeThatFits','TextProxy.sizeThatFits','Tabs18.swift','struct CCTextProxy {'),
    ('4TextV6LayoutV11isTruncated','Text.Layout.isTruncated','Tabs18.swift','struct CCTextLayout:'),
    ('21PHPickerConfigurationV26edgesWithoutContentMargins.*vg$','Photos.edges.get','Batch5.c','gptc_phpicker_get1('),
    ('21PHPickerConfigurationV26edgesWithoutContentMargins.*vs$','Photos.edges.set','Batch5.c','gptc_phpicker_set1('),
    ('12ChartContentPAAE10annotation8','Chart.annotation','G_Charts.swift','public func annotation<'),
    ('10SectorMarkV5angle','Chart.SectorMark','G_Charts.swift','struct CCChartSector:'),
    ('5UIKitE.*LayoutRegion','UIView.LayoutRegion','', ''),
]


def parameter(m, key, sym, start, p, spaces):
    if key == 'CoordinateSpace.scrollView':
        if '4axis' not in sym:
            return 'nearest'
        r, _ = m.sequence(start,p)
        return {0:'axis raw 0 (H)',1:'axis raw 1 (V)'}.get(r[0],'axis ?')
    if key.startswith('GeometryProxy.'):
        _, events = m.sequence(start,p)
        space = next((s for s in reversed(events) if s.startswith('23CoordinateSpaceProtocolP')), '')
        if 'scrollView' in space:
            previous = [a for a in spaces if start<=a<p]
            return ('~scrollView '+spaces[max(previous)]) if previous else '~scrollView'
        for name in ['global','local','named']:
            if name in space:
                return '~'+name
        return '?'
    if key in ('ScrollGeometry','ContentMarginPlacement','ListSectionSpacing'):
        if '06scrollC0' in sym:
            return 'scrollContent'
        if 'custom' in sym:
            if p==0x29e4120:
                return 'custom d8'
            if p==0x878ba98:
                return 'custom field load at 878ba90'
            r, _ = m.sequence(start,p)
            return 'custom '+str(r[32] if isinstance(r[32],float) else '?')
        return re.sub('[0-9]+','',sym.split('V')[1].split('ACvgZ')[0].split('AA')[0].split('So')[0])
    if key == 'Photos.edges.set' and p == 0x7e5c290:
        return 'raw 15'
    if key == 'Chart.annotation' and p in (0x20d248,0x20d5f0,0x213494):
        return 'center; spacing='+('0' if p==0x213494 else 'nil')
    if key == 'UIView.LayoutRegion':
        if 'bar6onEdge' in sym:
            return {
                0x180adf8: 'bar, top, [x19+32]',
                0x181d708: 'directional bar, x25, d8',
                0x1a1c3e0: 'directional bar, raw 2 or 8, 44',
                0x4a00724: 'bar, top, 48',
                0x4a007dc: 'directional bar, x22, 48',
            }.get(p,'bar ?')
        if sym.endswith('VMa') or sym.endswith('OMa'):
            return 'metadata'
        return next((k for k in ['safeArea','margins','directionalEdgeInsets','edgeInsets','layoutGuide']
                     if k in sym), '?')
    return ''


def export(app,cover,sites,out):
    rows = []
    for tag,m,starts,calls,grouping in inspect(app,cover,sites):
        binding = {}
        for kind in ('genuine','relocated'):
            for line in (ROOT/'data'/f'{kind}_{tag}.tsv').read_text().splitlines():
                if line:
                    cols=line.split('\t')
                    binding[cols[-1]]=cols[0]
        spaces = {}
        targets = []
        for sym in sorted(set(binding)-grouping):
            for pattern,key,file,anchor in INPUTS:
                if not re.search(pattern,sym):
                    continue
                loc = 'weak'
                if file:
                    lines=(Path('shim')/file).read_text(encoding='utf8').splitlines()
                    loc=file+':'+str(next(i for i,v in enumerate(lines,1) if anchor in v))
                else:
                    assert binding[sym]=='W'
                for p in calls[sym]:
                    assert m.stubs[m.dest(p)]==sym
                    begin = starts[bisect_right(starts,p)-1]
                    targets.append((key,sym,p,begin,loc))
                    if key=='CoordinateSpace.scrollView':
                        spaces[p]=parameter(m,key,sym,begin,p,{})
                break
        for key,sym,p,begin,loc in targets:
            arg=parameter(m,key,sym,begin,p,spaces) or "-"
            rows.append([key,loc,tag,f'{p:x}',f'{begin:x}',arg])
        del m
    with (out/'layout_support.tsv').open('w',encoding='utf8',newline='') as f:
        w=csv.writer(f,delimiter='\t',lineterminator='\n')
        w.writerow(['dependency','implementation','image','call','function','arguments'])
        w.writerows(sorted(rows,key=lambda r:(r[0],r[2],int(r[3],16))))
    print('supplemental calls', len(rows))


if __name__ == '__main__':
    export(*map(Path,sys.argv[1:]))
