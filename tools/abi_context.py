"""List imported Swift ABI calls near observed simulator UI crash frames.

Only report SDK import names and offsets. No code, private symbols or strings.
Use the unmodified image and its indirect symbol table on the build runner.
"""
from pathlib import Path
import struct
import sys


def report(buf, frames):
    def u32(i):
        return struct.unpack_from("<I", buf, i)[0]

    if u32(0) != 0xfeedfacf or u32(4) != 0x100000c:
        print("Need thin arm64")
        return
    stubs = []
    syms = indirect = base = None
    cmd = 32
    for _ in range(u32(16)):
        if u32(cmd) == 2:
            syms = struct.unpack_from("<4I", buf, cmd+8)
        elif u32(cmd) == 11:
            indirect = struct.unpack_from("<2I", buf, cmd+56)
        elif u32(cmd) == 25 and buf[cmd+8:cmd+24].strip(b'\0') == b'__TEXT':
            base = struct.unpack_from('<Q', buf, cmd+24)[0]
            for i in range(u32(cmd+64)):
                off = cmd+72+i*80
                if u32(off+64) & 255 == 8:  # S_SYMBOL_STUBS
                    addr, size = struct.unpack_from("<2Q", buf, off+32)
                    stubs.append((addr-base, size, u32(off+68), u32(off+72)))
        cmd += u32(cmd+4)
    if not stubs or syms is None or indirect is None:
        print("Missing indirect stubs")
        return

    def imported(target):
        for start, size, idx, stride in stubs:
            if stride and 0 <= target-start < size and (target-start) % stride == 0:
                slot = idx + (target-start)//stride
                if slot >= indirect[1]:
                    continue
                sym = u32(indirect[0]+4*slot)
                if sym >= syms[1]:
                    continue
                off = u32(syms[0]+16*sym)
                if off >= syms[3]:
                    continue
                name = buf[syms[2]+off:syms[2]+off+256].split(b'\0')[0]
                if name.startswith((b'_$s7SwiftUI', b'_$s7SwiftUICore', b'_$s9SwiftUI', b'_swift_', b'_$s11Observation', b'_$sSo7UIColor')):
                    return name.decode("ascii", errors="replace")
        return None

    for frame in frames:
        print(f"CGF frame +{frame:#x}")
        for off in range(frame-384, frame+112, 4):
            word = u32(off)
            if word >> 26 != 0b100101:
                continue
            target = off + (((word & 0x3ffffff) ^ 0x2000000)-0x2000000)*4
            symbol = imported(target)
            if symbol:
                print(f"  {off-frame:+#x} {symbol}")


if __name__ == "__main__":
    report(Path(sys.argv[1]).read_bytes(), [0x3cfd398, 0x3c2c418, 0xc97d0, 0x8e21348, 0x8e21114])
