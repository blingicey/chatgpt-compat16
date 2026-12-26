"""Reuse absent Swift dependencies of Claude 1.261223.19, without shifting ordinals."""
import struct


# Both 16.2 and 16.4 lack these five images. Keep compat last and the
# relative order of all five additions. Do not drop a present weak dylib.
SLOTS = (
    (114, '_Builtin_float', '/usr/lib/swift/libswiftCoreGraphics.dylib'),
    (121, '_math', '/usr/lib/swift/libswiftNetwork.dylib'),
    (122, '_errno', '/usr/lib/swift/libswiftPhotosUI.dylib'),
    (123, '_stdio', '/usr/lib/swift/libswiftUIKit.dylib'),
    (124, '_signal', '@rpath/libGPTCompat16.dylib'),
)


def reuse(b, table, count, additions, load_command):
    def word(at):
        return struct.unpack_from('<I', b, at)[0]

    # Require a single format-1 chained table, no classic bind/relocation
    # streams and no exported forwarders that could use a retired ordinal.
    off = 32
    loads = []
    chains = []
    for _ in range(word(16)):
        cmd, size = struct.unpack_from('<II', b, off)
        if cmd in (0xc, 0x80000018, 0x8000001f, 0x80000023):
            loads.append(off)
        elif cmd in (0x22, 0x80000022, 0x20) or (cmd == 0xb and word(off + 68)):
            raise ValueError('Unexpected classic bindings or lazy load')
        elif cmd == 0x80000034:
            f = word(off + 8)
            chains.append((f + word(f + 8), word(f + 16), word(f + 20)))
        elif cmd == 0x80000033 and any(b[word(off + 8):word(off + 8) + word(off + 12)]):
            raise ValueError('Expected an empty Claude export trie')
        off += size
    if chains != [(table, count, 1)] or len(loads) != 124 or additions != [s[2] for s in SLOTS]:
        raise ValueError('Unexpected Claude import or load layout')

    # Check every import, including weak and unused entries, before mapping
    # any provisional ordinal into an old slot. Change only the low byte.
    ordinals = b[table:table + 4 * count:4]
    mapping = {}
    changes = []
    for provisional, (slot, suffix, target) in enumerate(SLOTS, len(loads) + 1):
        off = loads[slot - 1]
        size = word(off + 4)
        source = f'/usr/lib/swift/libswift{suffix}.dylib'
        if word(off) != 0x80000018 or b[off + word(off + 8):off + size].split(b'\0')[0] != source.encode():
            raise ValueError(f'Unexpected Claude weak load #{slot}')
        if slot in ordinals or provisional not in ordinals:
            raise ValueError(f'Live source or unused destination at Claude ordinal #{slot}')
        mapping[provisional] = slot
        b[off:off + size] = load_command(target, size)
        changes.append(f'LC #{slot} {source} (0 binds) -> LC_LOAD_DYLIB {target} ({size} bytes)')
    for i, value in enumerate(ordinals):
        if value in mapping:
            b[table + 4 * i] = mapping[value]
    return changes
