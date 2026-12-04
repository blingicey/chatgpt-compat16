import collections, re, glob, sys, os
os.chdir(sys.argv[1])
allg = {}
for f in glob.glob('missing_*_cls.txt'):
    cur = None
    for l in open(f, encoding='utf8'):
        if l.startswith('####'): cur = l.split()[1]; continue
        if cur not in ('GENUINE', 'OBJC_OK') or l[:1] not in 'SW': continue
        p = l.rstrip('\n').split('\t'); s = p[-1]; k = p[0]
        if allg.get(s, ('W',))[0] != 'S': allg[s] = (k, p[1], cur)
print('unique', len(allg), 'strong', sum(1 for v in allg.values() if v[0] == 'S'))
c = collections.Counter()
for s, (k, lib, cur) in allg.items():
    if k != 'S': continue
    if s.startswith('_OBJC_'): t = 'objc'
    elif not s.startswith('_$s'): t = 'C'
    else:
        m = re.search(r'(Tq|Tb|Tl|Tn|Mp|Mn|Ma|N|Mf|WP|Wp|MV|Tu|QOMQ|TR|TA|Oh|Mq|Wl|vgZ|vg|fC|F|Tj|Tg5|Ts5|Wv|Wvd)$', s)
        t = m.group(1) if m else 'other'
    c[t] += 1
print(c.most_common())
print('OBJC:', [(l, s) for s, (k, l, cur) in allg.items() if k == 'S' and s.startswith('_OBJC_')])
print('C:', [(l, s) for s, (k, l, cur) in allg.items() if k == 'S' and not s.startswith('_$s') and not s.startswith('_OBJC_')])
print('other sample:', [s for s, (k, l, cur) in allg.items() if k == 'S' and s.startswith('_$s') and not re.search(r'(Tq|Tb|Tl|Tn|Mp|Mn|Ma|N|Mf|WP|Wp|MV|Tu|QOMQ|TR|TA|Oh|Mq|Wl|vgZ|vg|fC|F|Tj|Tg5|Ts5|Wv|Wvd)$', s)][:40])
