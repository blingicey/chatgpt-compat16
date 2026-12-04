"""Disassemble a named function from a Mach-O (uses LC_SYMTAB).
usage: disfunc.py <macho> <symbol-substring> [--n 80]"""
import sys, struct
from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM
path, pat = sys.argv[1], sys.argv[2]
n = int(sys.argv[sys.argv.index('--n') + 1]) if '--n' in sys.argv else 80
b = open(path, 'rb').read()
u32 = lambda o: struct.unpack_from('<I', b, o)[0]
off = 32; segs = []; symtab = None
for _ in range(u32(16)):
    cmd, size = struct.unpack_from('<II', b, off)
    if cmd == 0x19:
        va, vs, fo, fs = struct.unpack_from('<QQQQ', b, off+24); segs.append((va, fo, fs))
    elif cmd == 0x2: symtab = struct.unpack_from('<IIII', b, off+8)
    off += size
symoff, nsyms, stroff, strsize = symtab
syms = []
for i in range(nsyms):
    sx, ty, sect, desc, val = struct.unpack_from('<IBBHQ', b, symoff + i*16)
    name = b[stroff+sx:b.index(b'\0', stroff+sx)].decode('utf8', 'replace')
    if sect and val: syms.append((val, name))
syms.sort()
def v2o(va):
    for v, fo, fs in segs:
        if v <= va < v + fs: return fo + va - v
md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
addr2name = dict(syms)
for val, name in syms:
    if pat in name:
        print('=====', name, hex(val))
        o = v2o(val)
        for k, ins in enumerate(md.disasm(b[o:o + n*4], val)):
            extra = ''
            if ins.mnemonic in ('bl', 'b'):
                t = int(ins.op_str.lstrip('#'), 16); extra = '  ; ' + addr2name.get(t, '')
            print(f'  {ins.address:x}: {ins.mnemonic:8s}{ins.op_str}{extra}')
            if ins.mnemonic in ('ret', 'br') and k > 4: break
