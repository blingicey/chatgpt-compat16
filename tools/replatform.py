"""Mark a thin arm64 iOS Mach-O as iOS-Simulator (platform 7) so it loads in an arm64 simulator.
LC_BUILD_VERSION: platform 2 -> 7.  LC_VERSION_MIN_IPHONEOS (16 bytes) -> LC_BUILD_VERSION (24 bytes)
by rebuilding the load-command area (needs 8 bytes of header padding).
usage: replatform.py <file> [...]   (in place; non-Mach-O files are skipped)"""
import struct, sys

def fix(path):
    b = bytearray(open(path, 'rb').read())
    if len(b) < 32 or struct.unpack_from('<I', b, 0)[0] != 0xfeedfacf:
        return 'skip'
    ncmds, sizeofcmds = struct.unpack_from('<II', b, 16)
    off = 32; cmds = []; first_sect = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', b, off)
        if cmd == 0x19:
            for i in range(struct.unpack_from('<I', b, off+64)[0]):
                fo = struct.unpack_from('<I', b, off+72+i*80+48)[0]
                if fo and (first_sect is None or fo < first_sect): first_sect = fo
        cmds.append(bytearray(b[off:off+size])); off += size
    changed = False
    for i, c in enumerate(cmds):
        cmd = struct.unpack_from('<I', c, 0)[0]
        if cmd == 0x32 and struct.unpack_from('<I', c, 8)[0] == 2:
            struct.pack_into('<I', c, 8, 7); changed = True
        elif cmd == 0x25:   # LC_VERSION_MIN_IPHONEOS: version, sdk
            ver, sdk = struct.unpack_from('<II', c, 8)
            cmds[i] = bytearray(struct.pack('<IIIIII', 0x32, 24, 7, ver, sdk, 0)); changed = True
    if not changed:
        return 'unchanged'
    blob = b''.join(cmds)
    assert 32 + len(blob) <= (first_sect or len(b)), 'no header room'
    old_end = 32 + sizeofcmds
    b[32:32+len(blob)] = blob
    if len(blob) < sizeofcmds: b[32+len(blob):old_end] = b'\0' * (sizeofcmds - len(blob))
    struct.pack_into('<II', b, 16, len(cmds), len(blob))
    open(path, 'wb').write(b)
    return 'ok'

for p in sys.argv[1:]:
    r = fix(p)
    if r != 'skip': print(r, p)
