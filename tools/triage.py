"""Crash triage: show which imported symbols the code around a crash PC loads (adrp+ldr/add GOT refs).
usage: triage.py <macho> <image_offset_hex> [<image_offset_hex> ...] [--back 0x200]
Prints the disassembly window with GOT import names annotated."""
import sys, struct
from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

args = [a for a in sys.argv[1:] if not a.startswith('--')]
back = int(sys.argv[sys.argv.index('--back') + 1], 16) if '--back' in sys.argv else 0x180
path, offs = args[0], [int(x, 16) for x in args[1:] if x != hex(back)]
b = open(path, 'rb').read()
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
ncmds = u32(16); off = 32; segs = []; fix = None; text_va = None
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:
        name = b[off+8:off+24].split(b'\0')[0].decode()
        va, vs, fo, fs = struct.unpack_from('<QQQQ', b, off+24); segs.append((name, va, vs, fo, fs))
        if name == '__TEXT': text_va = va
    elif cmd == 0x80000034:
        fix = struct.unpack_from('<II', b, off+8)
    off += size
def va2off(va):
    for n, v, vs, fo, fs in segs:
        if v <= va < v + fs: return fo + va - v
fo = fix[0]
_, starts_off, imp_off, sym_off, imp_cnt, imp_fmt, _ = struct.unpack_from('<IIIIIII', b, fo)
names = []
for i in range(imp_cnt):
    v = u32(fo + imp_off + i*4)
    names.append((bytes(b[fo+sym_off+(v >> 9):]).split(b'\0', 1)[0].decode('utf8', 'replace'), (v >> 8) & 1))
binds = {}
for si in range(u32(fo + starts_off)):
    so = u32(fo + starts_off + 4 + si*4)
    if not so: continue
    base = fo + starts_off + so
    _, page_size, pfmt = struct.unpack_from('<IHH', b, base)
    seg_off = struct.unpack_from('<Q', b, base+8)[0]; pc = struct.unpack_from('<H', b, base+20)[0]
    segva = next(s[1] for s in segs if s[3] == seg_off)
    for p in range(pc):
        ps = struct.unpack_from('<H', b, base+22+p*2)[0]
        if ps == 0xffff: continue
        o = seg_off + p*page_size + ps
        while True:
            raw = struct.unpack_from('<Q', b, o)[0]
            if raw >> 63: binds[segva + (o - seg_off)] = names[raw & 0xffffff]
            nxt = (raw >> 51) & 0xfff
            if not nxt: break
            o += nxt * 4
md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
for crash in offs:
    va = text_va + crash; start = va - back
    code = b[va2off(start):va2off(start) + back + 0x20]
    regs = {}
    print(f'===== {path.split(chr(92))[-1]} +0x{crash:x}')
    for ins in md.disasm(code, start):
        note = ''
        ops = ins.op_str.replace(' ', '').split(',')
        if ins.mnemonic == 'adrp':
            regs[ops[0]] = int(ops[1].lstrip('#'), 16)
        elif ins.mnemonic in ('ldr', 'add') and len(ops) >= 2:
            src = ops[1].lstrip('[') if ins.mnemonic == 'ldr' else ops[1]
            if src in regs:
                imm = ops[2].rstrip(']').lstrip('#') if len(ops) > 2 else '0'
                try: addr = regs[src] + int(imm, 16)
                except ValueError: addr = None
                if addr in binds:
                    n, w = binds[addr]; note = f'   ; GOT -> {n}{" (weak)" if w else ""}'
                elif addr is not None: note = f'   ; 0x{addr:x}'
        mark = '>>' if ins.address == va else '  '
        print(f'{mark} {ins.address - text_va:8x}: {ins.mnemonic:7s} {ins.op_str}{note}')
