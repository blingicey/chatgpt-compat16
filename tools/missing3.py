"""Compare a Mach-O's imports with the iOS 16.5 SDK (.tbd from theos/sdks) the way dyld binds them
(two-level namespace: the symbol must be exported by the named lib or a lib it re-exports).

usage: missing3.py <imports.txt> <tbd_cache_dir> <out_prefix>
  imports.txt lines: "S|W \t <lib path or special ordinal> \t sym"   (from macho_scan.py)
writes <out_prefix>_genuine.tsv   "S|W \t libshort \t \t sym"      symbol exists nowhere on iOS 16
       <out_prefix>_relocated.tsv "S|W \t libshort \t /path/of/iOS16/lib \t sym"   exists, but in another lib
"""
import sys, os, re, urllib.request, collections

imports_txt, cache, prefix = sys.argv[1:4]
BASE = 'https://raw.githubusercontent.com/theos/sdks/master/iPhoneOS16.5.sdk/'
EXTRA = ['/usr/lib/swift/libswift%s.dylib' % n for n in
         ['UIKit', 'Network', 'PhotosUI', 'Photos', 'Foundation', 'WebKit', 'AVFoundation', 'os', 'Intents',
          'CoreAudio', 'Core', '_Concurrency', 'CoreLocation', 'Contacts', 'CoreMedia', 'MediaPlayer', 'CallKit',
          'CarPlay', 'CoreImage', 'MapKit', 'Metal', 'MetalKit', 'Dispatch', 'ObjectiveC', 'Darwin', 'simd',
          'CoreGraphics', 'QuartzCore', 'AVKit', 'GameKit', 'ARKit', 'Vision', 'NaturalLanguage', 'Accelerate']] + \
        ['/System/Library/Frameworks/%s.framework/%s' % (n, n) for n in
         ['SwiftUI', 'UIKit', 'Foundation', 'CoreFoundation', 'CoreTransferable', 'DeveloperToolsSupport',
          'UniformTypeIdentifiers', 'Combine', 'CoreGraphics', 'QuartzCore', 'MapKit', '_MapKit_SwiftUI',
          'Charts', 'AVFoundation', 'AVFAudio', 'AVKit', 'StoreKit', 'AuthenticationServices', 'PhotosUI', 'Photos',
          'WidgetKit', 'AppIntents', 'ActivityKit', 'Network', 'WebKit', 'SafariServices', 'JavaScriptCore']]

def tbd_rel(lib):
    p = lib.lstrip('/')
    if p.endswith('.dylib'): p = p[:-6]
    return p + '.tbd'

_raw = {}
def load(lib):
    """-> (exports set, [reexported install names]) or None when the lib is absent from the SDK"""
    if lib in _raw: return _raw[lib]
    rel = tbd_rel(lib); local = os.path.join(cache, rel.replace('/', os.sep))
    if not os.path.exists(local):
        os.makedirs(os.path.dirname(local), exist_ok=True)
        for pre in ('', 'System/Cryptexes/OS/'):
            try:
                urllib.request.urlretrieve(BASE + pre + rel, local); break
            except Exception:
                pass
    if not os.path.exists(local):
        _raw[lib] = None; return None
    txt = open(local, encoding='utf8', errors='replace').read()
    syms = set(); reexp = []
    for m in re.finditer(r'(objc-classes|objc-eh-types|objc-ivars|symbols|weak-symbols|thread-local-symbols|reexported-libraries)\s*:\s*\[(.*?)\]', txt, re.S):
        kind, body = m.group(1), m.group(2)
        if kind == 'reexported-libraries':
            reexp += [t.strip().strip("'\"") for t in re.split(r'[\s,]+', body) if t.strip().strip("'\"")]
            continue
        # tbd v4 "libraries: [ ... ]" inside reexported-libraries blocks are matched above via the outer key
        for tok in re.split(r'[\s,]+', body):
            tok = tok.strip().strip("'\"")
            if not tok: continue
            if kind == 'objc-classes': syms.update({'_OBJC_CLASS_$_' + tok, '_OBJC_METACLASS_$_' + tok})
            elif kind == 'objc-eh-types': syms.add('_OBJC_EHTYPE_$_' + tok)
            elif kind == 'objc-ivars': syms.add('_OBJC_IVAR_$_' + tok)
            else: syms.add(tok)
    # tbd v4: "reexported-libraries:" block (indented lines) holds quoted install names
    for m in re.finditer(r'^reexported-libraries:[ \t]*\n((?:[ \t]+.*\n)+)', txt, re.M):
        reexp += re.findall(r"'(/[^']+)'", m.group(1))
    _raw[lib] = (syms, sorted(set(reexp)))
    return _raw[lib]

_full = {}
def full(lib, depth=0):
    if lib in _full: return _full[lib]
    r = load(lib)
    if r is None: _full[lib] = None; return None
    s = set(r[0])
    if depth < 4:
        for x in r[1]:
            f = full(x, depth + 1)
            if f: s |= f
    _full[lib] = s
    return s

rows = []
for line in open(imports_txt, encoding='utf8'):
    k, lib, sym = line.rstrip('\n').split('\t', 2)
    rows.append((k, lib, sym))
libs = sorted({lib for _, lib, _ in rows if lib.startswith('/')} | set(EXTRA))
universe = {}
for lib in libs:
    f = full(lib)
    if f:
        for s in f: universe.setdefault(s, []).append(lib)

def short(lib): return lib.split('/')[-1]
def pick(cands):
    # prefer a Swift overlay dylib, then the most specific (non-umbrella) framework
    cands = sorted(cands, key=lambda l: (not l.startswith('/usr/lib/swift/'), l.count('/'), len(l)))
    return cands[0]

gen, rel = [], []
cnt = collections.Counter()
for k, lib, sym in rows:
    if not lib.startswith('/'): continue
    f = full(lib)
    if f is not None and sym in f:
        cnt['ok'] += 1; continue
    where = [l for l in universe.get(sym, []) if l != lib]
    if f is not None and where:
        rel.append(f'{k}\t{short(lib)}\t{pick(where)}\t{sym}'); cnt['relocated_' + k] += 1
    else:
        gen.append(f'{k}\t{short(lib)}\t\t{sym}'); cnt['genuine_' + k] += 1
open(prefix + '_genuine.tsv', 'w', encoding='utf8', newline='\n').write('\n'.join(gen) + '\n')
open(prefix + '_relocated.tsv', 'w', encoding='utf8', newline='\n').write('\n'.join(rel) + '\n')
print(dict(cnt), 'absent libs:', [l for l in libs if full(l) is None])
