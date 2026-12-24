"""ObjC API inventory from `clang -Xclang -ast-dump` text (stdin): every method / property of every
@interface, category and @protocol with the iOS version that introduced it.

Rows (TAB separated):
  M  kind  ver  vsrc  ckind  container  category  selector  return-type  flags
       kind   + or -
       ver    iOS version that introduced it, '-' when the headers do not say
       vsrc   m = attribute on the member, c = inherited from its category / protocol,
              k = inherited from the class the member belongs to, - = none
       ckind  I interface, C category, P protocol
       flags  p = property accessor (implicit), U = unavailable on iOS, D<ver> = deprecated, v = variadic
  Y  ver  vsrc  ckind  container  category  property  type  attributes   (getter=/setter= names resolved)
  I  class  super  ver  protocols(,)          class definition (ver '-' = no availability attribute)
  A  class  category  ver  protocols(,)       protocols adopted by a category / class extension
  P  protocol  ver  parents(,)

What the first version lost and this one keeps:
  * members without an attribute of their own inherit the availability of their category, protocol or class
    (ASWebAuthenticationSessionCallback +callbackWithCustomScheme:, UITraitChangeObservable
    -registerForTraitChanges:withHandler:, ...);
  * members with no availability at all are still listed (ver '-'): Apple forgot the attribute on some
    (-[AVCaptureConnection isVideoRotationAngleSupported:]); the runtime check decides for those;
  * class methods, implicit property accessors incl. getter=/setter= names, protocols adopted by classes.
`--old-out FILE` also writes the format of the first version (kind, ver, container, selector, type, class>=17)
for ver >= 17, to diff against the old api.tsv."""
import re, sys

OLD_OUT = sys.argv[sys.argv.index('--old-out') + 1] if '--old-out' in sys.argv else None
bad = []
METH = re.compile(r"^0x[0-9a-f]+ .*? ([-+]) ([A-Za-z_$][\w$:]*) '(.*)'( variadic)?$")
METH0 = re.compile(r"^0x[0-9a-f]+ (?:.* )?([-+]) ([A-Za-z_$][\w$:]*) '(.*)'( variadic)?$")
PROP = re.compile(r"^0x[0-9a-f]+ .*? ([A-Za-z_$][\w$]*) '([^']*)'(?::'([^']*)')?(.*)$")
REF = re.compile(r"^0x[0-9a-f]+ '([^']*)'")
AVAIL = re.compile(r'(?:^| )ios (\S+) (\S+) (\S+)( Unavailable)?')
LOC = re.compile(r'^(?:(?:line|col):[\d:]+|.*:\d+:\d+|.*sloc>+|0x[0-9a-f]+|<.*)$')

def ver(s):
    p = [int(x) for x in re.findall(r'\d+', s)[:2]]
    return tuple(p + [0] * (2 - len(p))) if p and p[0] else None
def vs(v): return '%d.%d' % v if v else '-'

class_ver = {}          # class -> introduced (or None)
out = set(); old = set()
cont = None; item = None

def parse_avail(rest, tgt):
    m = AVAIL.search(rest)
    if not m: return
    if m.group(4): tgt['U'] = True; return
    v = ver(m.group(1))
    if v and not tgt.get('v'): tgt['v'] = v
    d = ver(m.group(2))
    if d: tgt['D'] = d

def flush_item():
    global item
    it, item = item, None
    if not it or not cont: return
    c = cont
    if c['k'] == 'I': cls = c['n']; cat = ''
    elif c['k'] == 'C': cls = c.get('cls') or '?'; cat = c['n']
    else: cls = c['n']; cat = ''
    v = it.get('v'); src = 'm'
    if not v and c['k'] != 'I' and c.get('v'): v = c['v']; src = 'c'
    if not v and c['k'] != 'P' and class_ver.get(cls): v = class_ver[cls]; src = 'k'
    if not v: src = '-'
    fl = ''
    if it.get('implicit'): fl += 'p'
    if it.get('U') or c.get('U'): fl += 'U'
    if it.get('D'): fl += 'D' + vs(it['D'])
    if it.get('variadic'): fl += 'v'
    k17 = 'class>=17' if (class_ver.get(cls) or (c.get('v') if c['k'] == 'P' else None) or (0,))[0] >= 17 else ''
    if it['t'] == 'M':
        out.add(('M', it['kind'], vs(v), src, c['k'], cls, cat, it['sel'], it['type'], fl))
        if v and v[0] >= 17 and 'U' not in fl: old.add((it['kind'], vs(v), cls, it['sel'], it['type'], k17))
    else:
        at = it['attrs'].split()
        g = it.get('getter') or it['name']
        s = '' if 'readonly' in at else (it.get('setter') or 'set' + it['name'][0].upper() + it['name'][1:] + ':')
        kind = '+' if 'class' in at else '-'
        out.add(('Y', vs(v), src, c['k'], cls, cat, it['name'], it['type'], ' '.join(at + ['getter=' + g] + (['setter=' + s] if s else [])) + (' U' if 'U' in fl else '')))
        if v and v[0] >= 17 and 'U' not in fl:
            old.add((kind + 'p', vs(v), cls, g, it['type'], k17))
            if s: old.add((kind + 'p', vs(v), cls, s, it['type'], k17))

def close_cont():
    global cont
    flush_item()
    c, cont = cont, None
    if not c or not c.get('body'): return
    if c['k'] == 'I':
        out.add(('I', c['n'], c.get('super') or '', vs(c.get('v')), ','.join(c['protos'])))
    elif c['k'] == 'C':
        if c['protos']: out.add(('A', c.get('cls') or '?', c['n'], vs(c.get('v')), ','.join(c['protos'])))
    else:
        out.add(('P', c['n'], vs(c.get('v')), ','.join(c['protos'])))

for raw in sys.stdin:
    body = raw.lstrip('|` -')                       # tree prefix: 2 characters per level
    plen = len(raw) - len(body)
    if plen > 6 or (plen and raw[plen-2:plen] not in ('|-', '`-')): continue
    node, _, rest = body.rstrip('\n').partition(' ')
    if plen <= 2:                                   # translation unit / top-level declaration
        close_cont()
        if plen == 2 and node in ('ObjCInterfaceDecl', 'ObjCCategoryDecl', 'ObjCProtocolDecl'):
            toks = rest.split(' ')
            name = toks[-1] if toks and not LOC.match(toks[-1]) and toks[-1] not in ('implicit', 'referenced', 'used', 'invalid') else ''
            cont = {'k': {'ObjCInterfaceDecl': 'I', 'ObjCCategoryDecl': 'C', 'ObjCProtocolDecl': 'P'}[node], 'n': name, 'protos': [], 'body': False}
        continue
    if cont is None: continue
    if plen == 4:                                   # child of the container
        flush_item()
        if node == 'super':                         # "super ObjCInterface 0x.. 'NSObject'"
            mm = re.search(r"'([^']*)'", rest)
            if mm: cont['super'] = mm.group(1)
            cont['body'] = True
        elif node == 'ObjCInterface':
            mm = REF.match(rest)
            if mm and cont['k'] == 'C': cont['cls'] = mm.group(1)
        elif node == 'ObjCProtocol':
            mm = REF.match(rest)
            if mm: cont['protos'].append(mm.group(1))
            cont['body'] = True
        elif node == 'AvailabilityAttr':
            parse_avail(rest, cont)
            if cont['k'] == 'I' and cont.get('v'): class_ver.setdefault(cont['n'], cont['v'])
        elif node == 'ObjCMethodDecl':
            cont['body'] = True
            mm = METH.match(rest) or METH0.match(rest)
            if mm:
                t = mm.group(3); t = t.split("':'")[-1] if "':'" in t else t
                item = {'t': 'M', 'kind': mm.group(1), 'sel': mm.group(2), 'type': t, 'variadic': bool(mm.group(4)),
                        'implicit': bool(re.search(r' implicit (?:used |referenced )?[-+] ', rest))}
            else: bad.append(raw)
        elif node == 'ObjCPropertyDecl':
            cont['body'] = True
            mm = PROP.match(rest)
            if mm: item = {'t': 'Y', 'name': mm.group(1), 'type': mm.group(3) or mm.group(2), 'attrs': mm.group(4).strip()}
            else: bad.append(raw)
        elif node in ('ObjCIvarDecl', 'ObjCTypeParamDecl'): cont['body'] = True
        continue
    if plen == 6 and item is not None:              # child of a member
        if node == 'AvailabilityAttr': parse_avail(rest, item)
        elif node == 'UnavailableAttr': item['U'] = True
        elif node in ('getter', 'setter'):
            mm = re.search(r"'([^']*)'", rest)
            if mm: item[node] = mm.group(1)
close_cont()
for o in sorted(out): print('\t'.join(o))
if OLD_OUT: open(OLD_OUT, 'w').write(''.join('\t'.join(o) + '\n' for o in sorted(old)))
for l in bad[:20]: sys.stderr.write('unparsed: ' + l)
