"""Reference-run preparation (tools/ref_run.sh): make the ORIGINAL device build loadable in an iOS simulator
without changing its code. For every Mach-O in the app bundle: LC_LOAD_DYLIB commands whose library does not
exist in the simulator runtime are turned into LC_LOAD_WEAK_DYLIB (dyld then binds their symbols to NULL
instead of refusing to launch). The platform retarget itself is done by tools/replatform.py.

usage: route_refprep.py <ChatGPT.app> <simulator RuntimeRoot>"""
import os, struct, sys

app, root = sys.argv[1], sys.argv[2].rstrip('/')
if not os.path.exists(root + '/System/Library/Frameworks/UIKit.framework/UIKit'):
    print('runtime root has no framework binaries on disk; nothing weakened:', root)
    sys.exit(0)
for dirpath, _, files in os.walk(app):
    for fn in files:
        p = os.path.join(dirpath, fn)
        try:
            with open(p, 'rb') as f:
                if f.read(4) != b'\xcf\xfa\xed\xfe': continue
        except OSError:
            continue
        b = bytearray(open(p, 'rb').read())
        off = 32; changed = []; minos = None
        for _ in range(struct.unpack_from('<I', b, 16)[0]):
            cmd, size = struct.unpack_from('<II', b, off)
            if cmd == 0xc:                                    # LC_LOAD_DYLIB
                name = bytes(b[off + struct.unpack_from('<I', b, off + 8)[0]:off + size]).split(b'\0')[0].decode()
                if name.startswith('/') and not os.path.exists(root + name):
                    struct.pack_into('<I', b, off, 0x80000018)  # LC_LOAD_WEAK_DYLIB
                    changed.append(name)
            elif cmd == 0x32:
                v = struct.unpack_from('<I', b, off + 12)[0]; minos = '%d.%d' % (v >> 16, (v >> 8) & 255)
            off += size
        if changed:
            open(p, 'wb').write(b)
        print('%s minos=%s weakened=%s' % (os.path.relpath(p, app), minos, changed))
