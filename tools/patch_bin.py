"""Patch one profile Mach-O so dyld on iOS 16 can bind it.

usage: patch_bin.py <in> <out> <genuine.tsv> <relocated.tsv> [--report r.txt]

genuine.tsv / relocated.tsv lines: "S|W \t <lib short name> \t [where] \t sym" (from missing2.py *_cls.txt)

1. minos -> 16.0
2. load commands:
   - /usr/lib/swift/libswiftObservation|Synchronization.dylib -> @rpath/... (we ship real ones)
   - system frameworks absent on iOS 16 -> LC_LOAD_WEAK_DYLIB
   - + needed Swift overlays (libswiftUIKit/Network/PhotosUI) + @rpath/libGPTCompat16.dylib
3. imports:
   - relocated -> overlay ordinal
   - genuine data (descriptors, metadata, ObjC classes, constants) -> compat ordinal, weak (NULL unless compat exports it)
   - genuine functions / async fn pointers -> compat ordinal, strong (compat exports real impl or a trap stub)
   - $ss20__StaticArrayStorageCN -> libswiftCore $ss19__EmptyArrayStorageCN (renamed in place)
4. Executor / SerialExecutor conformances: enqueue(UnownedJob) witness -> enqueue(ExecutorJob) impl
5. code_<K>.tsv next to genuine_<K>.tsv, when present: single instructions replaced in __text, each pinned to the
   SHA-256 of its surrounding original code. Columns: C, offset, old word, new word, context start, length, SHA-256, note
Code signature is left stale (TrollStore re-signs)."""
import sys, struct, argparse, os, hashlib
sys.path.insert(0, os.path.dirname(__file__))
from symkind import kind
from program_header import MH_EXECUTE, check_program, make_room

ap = argparse.ArgumentParser()
ap.add_argument('inp'); ap.add_argument('out'); ap.add_argument('genuine'); ap.add_argument('relocated')
ap.add_argument('--report')
A = ap.parse_args()

COMPAT = '@rpath/libGPTCompat16.dylib'
ACTIVITY = '/System/Library/Frameworks/ActivityKit.framework/ActivityKit'
ACTIVITY_ROOTS = ('/System/Library/Frameworks', '/System/Library/PrivateFrameworks')
OVERLAYS = {'libswiftUIKit': '/usr/lib/swift/libswiftUIKit.dylib',
            'libswiftNetwork': '/usr/lib/swift/libswiftNetwork.dylib',
            'libswiftPhotosUI': '/usr/lib/swift/libswiftPhotosUI.dylib',
            'libswiftPhotos': '/usr/lib/swift/libswiftPhotos.dylib'}
SHIPPED = {'/usr/lib/swift/libswiftObservation.dylib': '@rpath/libswiftObservation.dylib',
           '/usr/lib/swift/libswiftSynchronization.dylib': '@rpath/libswiftSynchronization.dylib'}
ABSENT_FW = ('AlarmKit', 'DeclaredAgeRange', 'FinanceKit', 'FinanceKitUI', 'ManagedApp', 'MarketplaceKit', 'Symbols',
             'TranslationUIProvider', 'Translation', 'ExtensionFoundation', 'ExtensionKit', 'BrowserEngineKit',
             'TipKit', 'JournalingSuggestions', 'SensitiveContentAnalysis', 'AccessorySetupKit',
             'LockedCameraCapture', 'WorkoutKit', 'ContactProvider', 'FoundationModels', 'ImagePlayground',
             'DeviceDiscoveryUI', 'PaperKit')
# New Swift overlays and Darwin splits. Moving their imports does not remove a
# strong load command. The image must also be loadable on an older system.
ABSENT_LIBS = tuple('/usr/lib/swift/libswift' + lib + '.dylib'
                    for lib in ('_errno', '_stdio', '_math', '_signal', 'XPC'))
STATIC_ARRAY = '_$ss20__StaticArrayStorageCN'
EMPTY_ARRAY = '_$ss19__EmptyArrayStorageCN'

# default impls only reachable through requirements that iOS 16 doesn't have
NULL_EXACT = {
    '_$sScFsE7enqueueyys3JobVnF', '_$sScFsE7enqueueyyScJF',
    '_$sScfsE31isSameExclusiveExecutionContext5otherSbx_tF', '_$sScfsE13checkIsolatedyyF',
}
SKIP_LIBS = ('libswiftObservation.dylib', 'libswiftSynchronization.dylib')   # handled by shipped libs

b = bytearray(open(A.inp, 'rb').read())
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
assert u32(0) == 0xfeedfacf, 'thin arm64 expected'
ncmds, sizeofcmds = struct.unpack_from('<II', b, 16)
program = u32(12) == MH_EXECUTE
before = (ncmds, 32 + sizeofcmds)
uuid = None
log = []

segs = []; dylibs = []; rpaths = []; fix = None; off = 32; first_text = None
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:
        name = b[off+8:off+24].split(b'\0')[0].decode()
        vmaddr, vmsize, fileoff, filesize = struct.unpack_from('<QQQQ', b, off+24)
        nsects = u32(off+64); sects = []
        for i in range(nsects):
            so = off + 72 + i*80
            sn = b[so:so+16].split(b'\0')[0].decode()
            addr, sz = struct.unpack_from('<QQ', b, so+32); fo_ = u32(so+48)
            sects.append((sn, addr, sz, fo_))
            if name == '__TEXT' and fo_ and (first_text is None or fo_ < first_text): first_text = fo_
        segs.append((name, vmaddr, vmsize, fileoff, filesize, sects))
        sflags = u32(off+68)
        if sflags & 0x10:   # SG_READ_ONLY: iOS 16 libobjc still writes __objc_protorefs/selrefs there
            struct.pack_into('<I', b, off+68, sflags & ~0x10); log.append(f'{name}: cleared SG_READ_ONLY')
    elif cmd in (0xc, 0x80000018, 0x8000001f, 0x80000023):
        no = off + u32(off+8)
        path = b[no:off+size].split(b'\0')[0].decode()
        if path == ACTIVITY:
            # One strong dependency and the same ordinal on every OS. dyld
            # finds the public framework first, then the 16.0 private image.
            path = '@rpath/ActivityKit.framework/ActivityKit'
            b[no:off+size] = (path.encode() + b'\0').ljust(off + size - no, b'\0')
            log.append(f'LC {ACTIVITY} -> {path}')
        elif path in SHIPPED:
            b[no:off+size] = (SHIPPED[path].encode() + b'\0').ljust(off + size - no, b'\0')
            log.append(f'LC {path} -> {SHIPPED[path]}'); path = SHIPPED[path]
        elif cmd == 0xc and (path in ABSENT_LIBS or any(path == f'/System/Library/Frameworks/{f}.framework/{f}' for f in ABSENT_FW)):
            struct.pack_into('<I', b, off, 0x80000018); log.append(f'LC weak {path}')
        dylibs.append(path)
    elif cmd == 0x1b:
        uuid = b[off+8:off+24].hex()
    elif cmd == 0x8000001c:
        rpaths.append(b[off + u32(off+8):off+size].split(b'\0')[0].decode())
    elif cmd == 0x32:
        if u32(off+12) > (16 << 16):
            struct.pack_into('<I', b, off+12, 16 << 16); log.append('minos -> 16.0')
    elif cmd == 0x80000034:
        fix = struct.unpack_from('<II', b, off+8)
    off += size
lc_end = 32 + sizeofcmds
if '@rpath/ActivityKit.framework/ActivityKit' in dylibs:
    for root in ACTIVITY_ROOTS:
        if root in rpaths: continue
        raw = root.encode() + b'\0'
        size = (12 + len(raw) + 7) & ~7
        assert lc_end + size <= first_text, 'no header room for ActivityKit rpath'
        b[lc_end:lc_end+size] = (struct.pack('<III', 0x8000001c, size, 12) + raw).ljust(size, b'\0')
        lc_end += size; ncmds += 1; sizeofcmds += size
        log.append(f'+LC_RPATH {root}')

    # Header reuse scans all commands, including these new search paths.
    struct.pack_into('<II', b, 16, ncmds, sizeofcmds)

def va2off(va):
    for name, vmaddr, vmsize, fileoff, filesize, _ in segs:
        if vmaddr <= va < vmaddr + filesize: return fileoff + va - vmaddr
    raise ValueError(hex(va))
def sect(seg, sn):
    for name, *_r, sects in segs:
        if name == seg:
            for s in sects:
                if s[0] == sn: return s

def rows(path):
    out = []
    for line in open(path, encoding='utf-8-sig'):
        f = line.rstrip('\n').split('\t')
        if len(f) >= 3 and f[0] in ('S', 'W'): out.append(f)
    return out
REL = rows(A.relocated); GEN = rows(A.genuine)

# A concrete Swift parameter pack has a length as its first key argument.
# Swift 5.7 walks key *type parameters* as metadata pointers. For a profile
# with a matching runtime bridge only, don't visit this non-pointer as a type.
directory, leaf = os.path.split(A.genuine)
packs = os.path.join(directory, leaf.replace('genuine_', 'pack_', 1))
if leaf.startswith('genuine_') and os.path.isfile(packs):
    sec = sect('__TEXT', '__constg_swiftt')
    from claude_packs import lower
    with open(packs, encoding='utf-8-sig') as f:
        pack_rows = [line.strip().split('\t') for line in f if line.strip() and not line.startswith('#')]
    lower(b, sec, {int(offset, 0): name for offset, name in pack_rows}, log)

def rel_path(w): return w if w.startswith('/') else OVERLAYS[w]
need_rel = sorted({rel_path(f[2]) for f in REL})
# Keep new ordinals provisional until all chained imports have been retargeted.
additions = [path for path in need_rel + [COMPAT] if path not in dylibs]
load_log = len(log)
dylibs.extend(additions)
ordinal = {p: i+1 for i, p in enumerate(dylibs)}
ORD_COMPAT = ordinal[COMPAT]
assert len(dylibs) < 0xf0, f'too many dylibs for import format 1: {len(dylibs)}'

fo, fs = fix
_, starts_off, imp_off, sym_off, imp_cnt, imp_fmt, _ = struct.unpack_from('<IIIIIII', b, fo)
assert imp_fmt == 1, imp_fmt
imports = []
for i in range(imp_cnt):
    v = u32(fo + imp_off + i*4)
    start = fo + sym_off + (v >> 9)
    nm = b[start:b.index(0, start, fo + fs)].decode('utf8', 'replace')
    imports.append([v & 0xff, (v >> 8) & 1, nm])
by_name = {}
for i, (lib, w, nm) in enumerate(imports): by_name.setdefault(nm, []).append(i)

def set_imp(i, lib, weak):
    v = u32(fo + imp_off + i*4)
    v = (v & ~0x1ff) | (lib & 0xff) | ((1 if weak else 0) << 8)
    struct.pack_into('<I', b, fo + imp_off + i*4, v); imports[i][0] = lib; imports[i][1] = weak

cnt = {'reloc': 0, 'func': 0, 'asyncfp': 0, 'data': 0, 'null': 0, 'weakfunc': 0}
for f in REL:
    for i in by_name.get(f[-1], []):
        set_imp(i, ordinal[rel_path(f[2])], imports[i][1]); cnt['reloc'] += 1
targets = {}
for f in GEN:
    sym = f[-1]
    if f[1] in SKIP_LIBS: continue
    for i in by_name.get(sym, []):
        if sym == STATIC_ARRAY:
            # rename the import string in place (27 < 28 bytes) and bind it to libswiftCore
            v = u32(fo + imp_off + i*4); so = fo + sym_off + (v >> 9)
            b[so:so+len(STATIC_ARRAY)] = EMPTY_ARRAY.encode().ljust(len(STATIC_ARRAY), b'\0')
            set_imp(i, ordinal['/usr/lib/swift/libswiftCore.dylib'], 0); log.append('static array storage -> __EmptyArrayStorage')
            continue
        k = kind(sym)
        if sym in NULL_EXACT:
            set_imp(i, ORD_COMPAT, 1); cnt['null'] += 1
        elif k == 'data':
            # Static Swift arrays bind their refcount word to an absolute value.
            # A missing value here cannot be replaced by a NULL or code address.
            required = (sym == '__swiftImmortalRefCount' or sym.startswith(('_SKAdNetworkCoarseConversionValue',
                        '_$s11ActivityKit', '_$s7SwiftUI4ViewPAAE10fontDesign')))
            set_imp(i, ORD_COMPAT, imports[i][1] if required else 1)
            cnt['data'] += 1; targets[sym] = 'D'
        elif imports[i][1]:
            set_imp(i, ORD_COMPAT, 1); cnt['weakfunc'] += 1      # availability-guarded newer API: leave NULL
        else:
            set_imp(i, ORD_COMPAT, 0); cnt[k] += 1; targets[sym] = 'A' if k == 'asyncfp' else 'F'
log.append(f'imports retargeted: {cnt}')

# Functions iOS 16 has, but which behave differently from the systems the app was built for (shim/Redirect16.swift).
# The import gets a shorter name, one that only libGPTCompat16 exports, so the library itself still reaches the system.
redirects = os.path.join(directory, leaf.replace('genuine_', 'redirect_', 1))
if leaf.startswith('genuine_') and os.path.isfile(redirects):
    at = [u32(fo + imp_off + i*4) >> 9 for i in range(imp_cnt)]
    end = [b.index(0, fo + sym_off + a, fo + fs) - fo - sym_off for a in at]
    with open(redirects, encoding='utf-8') as f:
        wanted = [line.rstrip('\n').split('\t') for line in f if line.strip() and not line.startswith('#')]
    for was, new in wanted:
        ids = by_name.get(was, [])
        if not ids or not new.startswith('_cc16_') or len(new) > len(was):
            sys.exit(f'{redirects}: cannot rename {was}')
        for i in ids:
            # Another name may begin inside this one, or end with it.
            if any(j not in ids and at[j] <= at[i] + len(was) and end[j] >= at[i] for j in range(imp_cnt)):
                sys.exit(f'{redirects}: {was} shares its text with another import')
            so = fo + sym_off + at[i]
            b[so:so+len(was)] = new.encode().ljust(len(was), b'\0')
            set_imp(i, ORD_COMPAT, 0); imports[i][2] = new
        targets[new] = 'F'
    log.append(f'imports redirected: {len(wanted)}')

# ---- chained fixups: GOT vaddr -> import index
seg_count = u32(fo + starts_off); binds = {}
for si in range(seg_count):
    so = u32(fo + starts_off + 4 + si*4)
    if not so: continue
    base = fo + starts_off + so
    size, page_size, pfmt = struct.unpack_from('<IHH', b, base)
    seg_off_ = struct.unpack_from('<Q', b, base+8)[0]; page_count = struct.unpack_from('<H', b, base+20)[0]
    assert pfmt in (2, 6), f'pointer format {pfmt}'
    segva = next(s[1] for s in segs if s[3] == seg_off_)
    for p in range(page_count):
        ps = struct.unpack_from('<H', b, base+22+p*2)[0]
        if ps == 0xffff: continue
        assert not ps & 0x8000, 'multi-start pages unsupported'
        o = seg_off_ + p*page_size + ps
        while True:
            raw = struct.unpack_from('<Q', b, o)[0]
            if raw >> 63: binds[segva + (o - seg_off_)] = raw & 0xffffff
            nxt = (raw >> 51) & 0xfff
            if not nxt: break
            o += nxt * 4

decoder = os.path.join(directory, leaf.replace('genuine_', 'decoder_', 1))
if leaf.startswith('genuine_') and os.path.isfile(decoder):
    from claude_decoder import adapt, METHOD
    with open(decoder, encoding='utf-8-sig') as f:
        layout, = (line.split() for line in f if line.strip() and not line.startswith('#'))
    log.append(adapt(b, layout, binds, imports, fo + imp_off, ORD_COMPAT))
    del targets[METHOD]  # descriptor removed, its only live call now uses Tj
    from claude_empty import adapt as adapt_names
    adapt_names(b, log, imports, fo + imp_off, fo + sym_off, ORD_COMPAT)
    from claude_intents import hide_ask_buttons
    hide_ask_buttons(b, log)

def rel_indirect(addr):
    d = struct.unpack_from('<i', b, va2off(addr))[0]
    if d & 1:
        got = addr + (d & ~1)
        if got in binds: return ('import', imports[binds[got]][2])
        raw = struct.unpack_from('<Q', b, va2off(got))[0]
        return ('local', raw & 0xfffffffff)
    return ('local', addr + d)

s = sect('__TEXT', '__swift5_proto'); patched = 0
for k in range(s[2] // 4 if s else 0):
    ent = s[1] + k*4
    cd = ent + struct.unpack_from('<i', b, va2off(ent))[0]
    try: _, pv = rel_indirect(cd)
    except ValueError: continue
    if pv not in ('_$sScFMp', '_$sScfMp'): continue
    flags = u32(va2off(cd + 12)); p = cd + 16
    if flags & (1 << 6): p += 4
    p += 12 * ((flags >> 8) & 0xff)
    if not flags & (1 << 16): continue
    n = u32(va2off(p)); p += 4; ents = {}
    for j in range(n):
        ra = p + j*8
        _, rv = rel_indirect(ra)
        ents[rv] = (ra, ra + 4 + struct.unpack_from('<i', b, va2off(ra + 4))[0])
    P = 'ScF' if pv == '_$sScFMp' else 'Scf'
    old = ents.get(f'_$s{P}7enqueueyyScJFTq'); new = ents.get(f'_$s{P}7enqueueyys11ExecutorJobVnFTq')
    if old and new:
        ra, _ = old
        struct.pack_into('<i', b, va2off(ra + 4), new[1] - (ra + 4)); patched += 1
log.append(f'executor witnesses patched: {patched}')

def load_command(path, size=None):
    raw = path.encode() + b'\0'
    if size is None:
        size = (24 + len(raw) + 7) & ~7
    if 24 + len(raw) > size:
        raise ValueError(f'LC_LOAD_DYLIB does not fit: {path}')
    return (struct.pack('<IIIIII', 0xc, size, 24, 2, 0x10000, 0x10000) + raw).ljust(size, b'\0')

changes = []
if program and uuid == '4fd9e70cfb133da59571a8baa090e45a':
    from claude_header import reuse
    changes = reuse(b, fo + imp_off, imp_cnt, additions, load_command)
else:
    for path in additions:
        command = load_command(path)
        if lc_end + len(command) > first_text:
            raise ValueError('no header room')
        b[lc_end:lc_end+len(command)] = command
        lc_end += len(command); ncmds += 1; sizeofcmds += len(command)
        changes.append(f'+LC_LOAD_DYLIB {path}')
    struct.pack_into('<II', b, 16, ncmds, sizeofcmds)
if program:
    renamed = make_room(b)
    if renamed: changes.append(f'system frameworks named by the search path: {renamed}')
    count, end = check_program(b)
    changes.append(f'MH_EXECUTE: {before[0]} commands / {before[1]} bytes -> {count} commands / {end} bytes')
log[load_log:load_log] = changes
code = os.path.join(os.path.dirname(A.genuine), os.path.basename(A.genuine).replace('genuine_', 'code_', 1))
if code != A.genuine and os.path.exists(code):
    _, tva, tsize, toff = sect('__TEXT', '__text')
    for line in open(code, encoding='utf-8'):
        if not line.startswith('C\t'): continue
        _, at, was, new, start, length, digest, note = line.rstrip('\n').split('\t')
        at, was, new, start, length = int(at, 16), int(was, 16), int(new, 16), int(start, 16), int(length)
        if (at | start | length) & 3 or not tva <= start <= at < start + length <= tva + tsize:
            sys.exit(f'{code}: bad range {line}')
        o = va2off(start)
        if hashlib.sha256(b[o:o+length]).hexdigest() != digest:
            sys.exit(f'{code}: code at {start:#x} is not the expected build')
        if u32(va2off(at)) != was: sys.exit(f'{code}: instruction at {at:#x} differs')
        struct.pack_into('<I', b, va2off(at), new)
        log.append(f'code {at:#x} {was:08x} -> {new:08x} {note}')

open(A.out, 'wb').write(b)
log.append(f'compat targets: F={sum(1 for v in targets.values() if v=="F")} A={sum(1 for v in targets.values() if v=="A")} D={sum(1 for v in targets.values() if v=="D")}')
print('\n'.join(log))
if A.report:
    open(A.report, 'w', encoding='utf8', newline='\n').write(
        '\n'.join('#' + l for l in log) + '\n' + ''.join(f'{v}\t{k}\n' for k, v in sorted(targets.items())))
