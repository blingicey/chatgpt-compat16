"""List ObjC methods/properties introduced in iOS 17.0+ from `clang -ast-dump` text (stdin).
Output: <kind +/-/p><TAB><ios version><TAB><class/protocol><TAB><selector><TAB><type>"""
import re, sys
CONT = re.compile(r'(ObjCInterfaceDecl|ObjCCategoryDecl|ObjCProtocolDecl) 0x')
ctx = ctxind = None; cver = None; item = None; out = set()
def flush():
    global item
    if item and item['v'] and item['v'][0] >= 17:
        for s in item['sels']: out.add((item['k'], '%d.%d' % item['v'], ctx, s, item['t'], 'class>=17' if cver and cver[0] >= 17 else ''))
    item = None
for l in sys.stdin:
    m = re.match(r'^([|` \-]*)(\S.*)$', l)
    if not m: continue
    ind, b = len(m.group(1)), m.group(2)
    if ind <= 2:
        flush(); ctx = None
        if CONT.match(b):
            c = re.sub(r"<[^>]*>+", '', b); names = re.findall(r'\b([A-Z_a-z]\w+)\b', re.sub(r'0x[0-9a-f]+|(line|col):[\d:]+|\bprev\b|\bimplicit\b|<\S*', ' ', c))
            ctx = names[-1] if names else '?'; cat = b.startswith('ObjCCategoryDecl'); cver = None
        continue
    if ctx is None: continue
    if ind == 4 or ind == 3:
        if b.startswith('ObjCInterface 0x'):
            mm = re.search(r"'(\w+)'", b)
            if mm and cat: ctx = mm.group(1); cat = False
            continue
        if b.startswith('AvailabilityAttr'):
            flush(); mm = re.search(r' ios (\d+)(?:\.(\d+))?', b)
            if mm: cver = (int(mm.group(1)), int(mm.group(2) or 0))
            continue
        flush()
        mm = re.match(r"ObjCMethodDecl 0x\S+ .*?(?:> |>+ )(?:\S+ )?(?:implicit )?([-+]) (\S+) '(.*)'", b)
        if mm: item = {'k': mm.group(1), 'sels': [mm.group(2)], 't': mm.group(3), 'v': None}; continue
        mm = re.match(r"ObjCPropertyDecl 0x\S+ .*?> (?:\S+:\d+(?::\d+)* )?(\w+) '([^']*)'(?::'[^']*')?(.*)", b)
        if mm:
            n, t, at = mm.groups(); s = [n]
            if 'readonly' not in at: s.append('set' + n[0].upper() + n[1:] + ':')
            item = {'k': '+p' if ' class' in at else '-p', 'sels': s, 't': t, 'v': None}
        continue
    if item:
        mm = re.match(r"getter ObjCMethod 0x\S+ '(\S+)'", b)
        if mm and item['sels']: item['sels'][0] = mm.group(1)
        if b.startswith('AvailabilityAttr'):
            mm = re.search(r' ios (\d+)(?:\.(\d+))?', b)
            if mm: item['v'] = (int(mm.group(1)), int(mm.group(2) or 0))
flush()
for o in sorted(out): print('\t'.join(o))
