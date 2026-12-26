"""Drop the one newer JSONDecoder override in Claude 1.261223.19.

The 16.x superclass has no such vtable slot. A nonzero synthetic Tq would
be unsafe here: the method lookup expects a descriptor in the superclass.
Use the existing compatibility dispatch thunk for the direct super call.
"""
import struct


BASE = "_$s10Foundation11JSONDecoderC"
DECODE = BASE + "6decode_4fromxxm_AA4DataVtKSeRzlFTq"
INIT = BASE + "ACycfCTq"
CONFIG = BASE + "6decode_4from13configurationxxm_AA4DataV21DecodingConfigurationQztKAA013DecodableWithH0RzlF"
METHOD, THUNK = CONFIG + "Tq", CONFIG + "Tj"


def adapt(b, layout, binds, imports, table, compat):
    def check(cond, what):
        if not cond:
            raise ValueError("Unexpected Claude JSONDecoder " + what)

    def word(at):
        return struct.unpack_from("<I", b, at)[0]

    def target(at):
        return at + struct.unpack_from("<i", b, at)[0]

    def symbol(at):
        return imports[binds[0x100000000 + at]][2]

    def check_row(at, method, implementation):
        check(target(at) & 1 and symbol(target(at) - 1) == BASE + "Mn", "superclass")
        check(target(at + 4) & 1 and symbol(target(at + 4) - 1) == method, "method")
        check(target(at + 8) == implementation, "implementation")

    # The class descriptor uses indirect references through chained slots.
    # The trailing relative pointer must stay immediately after the table.
    desc, call = (int(v, 0) for v in layout)
    name = target(desc + 8)
    check(word(desc) == 0x62010050 and b[name:name+16] == b"TapeJSONDecoder\0", "class")
    count = desc + 60
    check(word(count) == 3, "override count")
    check_row(count + 4, DECODE, 0x362ea8)
    check_row(count + 16, METHOD, 0x16bbac0)
    check_row(count + 28, INIT, 0x2a78118)
    check(target(count + 40) == 0x4cc0f50, "trailing pointer")

    # adrp x1 / ldr x1 loads the second and only other reference to Tq.
    # Check the lookup stub target and the subsequent mov x9,x0 / blr x9.
    old = binds[0x100000000 + target(count + 20) - 1]
    new = binds[0x104a46520]
    check(imports[old] == [compat, 1, METHOD] and imports[new] == [compat, 0, THUNK], "imports")
    check(sorted(k for k, i in binds.items() if i == old) == [0x104962ae0, 0x104a46528], "bindings")
    check(word(call) == 0xf0019c41 and word(call + 4) == 0xf9429421, "lookup load")
    branch = word(call + 8)
    stub = call + 8 + ((branch & 0x3ffffff) << 2)
    check(branch >> 26 == 0x25 and stub == 0x391b584 and
          struct.unpack_from("<3I", b, stub) == (0xf0008950, 0xf942b610, 0xd61f0200) and
          symbol(0x4a46568) == BASE + "Mu", "lookup stub")
    check(word(call + 12) == 0xaa0003e9 and word(call + 40) == 0xd63f0120, "indirect call")

    # Compact out the newer override. Rebase all three fields of init and
    # the trailing pointer, retaining low-bit tags. Do not shift other data.
    struct.pack_into("<I", b, count, 2)
    for at in range(count + 16, count + 32, 4):
        struct.pack_into("<i", b, at, target(at + 12) - at)
    b[count + 32:count + 44] = bytes(12)
    check_row(count + 4, DECODE, 0x362ea8)
    check_row(count + 16, INIT, 0x2a78118)
    check(target(count + 28) == 0x4cc0f50, "compacted trailing pointer")

    # Reuse the real strong Tj import record (including its string offset).
    # The old descriptor slot is now unused. The remaining code loads Tj
    # into x1, then uses it directly as the result of the method lookup.
    struct.pack_into("<I", b, table + old*4, word(table + new*4))
    imports[old] = imports[new].copy()
    struct.pack_into("<I", b, call + 8, 0xaa0103e0)  # mov x0,x1
    return f"TapeJSONDecoder +{desc:#x}: keep decode/init, super +{call:#x} Tq -> strong Tj"
