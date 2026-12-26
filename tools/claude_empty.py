"""Lower the empty ChatFeatures and chart types of Claude 1.261223.19.

Both the runtime's own witness decoder and the app's compressed-name
decoder must see these changes. Do not depend on an imported name lookup
being called for a tagged Body or for an opaque underlying type.
"""
import hashlib
import struct

DESC = 0x7000
ACCESS = 0x7040
EMPTY_KEYS = 0x7060
INDEX = 0x7100
POOL = 0x3A57668
BLOCKS = 0x3A517C0
COUNT = 96924
EMPTY = (0xB41C, 0x117EC, 0x117ED, 0x117EE)
PLOTS = (
    0xBCC6, 0xBCC9, 0xBD6F, 0x128A8, 0x128ED, 0x128F2, 0x128FD, 0x12ADB, 0x12ADC,
    0x13DAF, 0x13F5E, 0x140E4, 0x1427C, 0x1427D, 0x15694, 0x15889, 0x158AA,
    0x158B7, 0x158BC, 0x158C9, 0x15A7D, 0x16D51, 0x171D5, 0x172E2, 0x17566,
)


def check(test, label):
    if not test:
        raise ValueError("Claude 1.261223.19 type layout mismatch: " + label)


def word(b, at):
    return struct.unpack_from("<I", b, at)[0]


def rel(b, at):
    return at + struct.unpack_from("<i", b, at)[0]


def branch(at, dest, cond=None):
    check(not (dest - at) % 4, "unaligned branch")
    imm = (dest - at) // 4
    bits = 26 if cond is None else 19
    check(-(1 << (bits - 1)) <= imm < 1 << (bits - 1), "branch range")
    imm &= (1 << bits) - 1
    return 0x14000000 | imm if cond is None else 0x54000000 | (imm << 5) | cond


def address(reg, at, target, page=False):
    delta = (target >> 12) - (at >> 12) if page else target - at
    check(-0x100000 <= delta < 0x100000, "ADR(P) range")
    return (0x90000000 if page else 0x10000000) | ((delta & 3) << 29) | ((delta & 0x1ffffc) << 3) | reg


def empty_descriptor(b):
    # The stub's imported swift_getGenericMetadata is already routed to
    # ClaudePack. Preserve x0 (metadata request); replace the dummy metatype
    # in x1 with five zero keys, and pass the *real* type descriptor in x2.
    # The accessor returns the app's genuine zero-arity specialization.
    real = 0x425EED8
    check(32 + word(b, 20) <= DESC and not any(b[DESC:INDEX+32]), "header space")
    check(rel(b, real+4) == 0x4325338 and rel(b, real+12) == 0x31A7C0 and
          struct.unpack_from("<4HB", b, real+36) == (1, 3, 5, 0, 0), "lowered ChatFeatures")
    check(struct.unpack_from("<3I", b, 0x392D7C4) == (0xf0008910, 0xf9433210, 0xd61f0200),
          "generic metadata import stub")
    # A single type parameter keeps both substitution slots in the original
    # mangling (constructor, bound type), including AL in SettingsFlow.
    # Int.Type has the same encoded length as the empty-pack operand.
    struct.pack_into("<Iiii5I4HB", b, DESC, 0xd1, 0x4325338-DESC-4, 48-8, ACCESS-DESC-12,
                     0, 0, 0, 0, 0, 1, 0, 1, 0, 0x80)
    b[DESC+48:DESC+61] = b"CCEmptyShape\0"
    struct.pack_into("<4I", b, ACCESS,
                     address(1, ACCESS, EMPTY_KEYS),
                     address(2, ACCESS+4, real, True),
                     0x91000042 | ((real & 4095) << 10),
                     branch(ACCESS+12, 0x392D7C4))
    # The indexed decoder bounds-checks an 0x0b reference against 0x6c56.
    # Handle two new ordinals (empty, single query) on the out-of-range edge, preserving
    # the original rejection of all larger indices. Do not replace the real
    # ChatFeatures entry in __swift5_types or touch its six-element callers.
    check(word(b, 0x3B79E88) == 0x6c56 and rel(b, 0x469F790) == real and
          word(b, 0x2C454) == 0xeb0b011f and word(b, 0x2C458) == branch(0x2C458, 0x2C56C, 2) and
          word(b, 0x2C4C4) == 0xa8c17bfd and word(b, 0x2C4C8) == 0xd65f03c0, "indexed reference")
    struct.pack_into("<I", b, 0x2C458, branch(0x2C458, INDEX, 2))
    struct.pack_into("<8I", b, INDEX,
                     branch(INDEX, INDEX+24, 0),   # b.eq empty
                     0x9100056b, 0xeb0b011f,       # add x11,x11,#1; cmp x8,x11
                     branch(INDEX+12, 0x2C56C, 1), # b.ne fail
                     address(0, INDEX+16, 0x7200), branch(INDEX+20, 0x2C4C4),
                     address(0, INDEX+24, DESC), branch(INDEX+28, 0x2C4C4))
    check(rel(b, 0x3FC63E8) == 0x3E5919D and rel(b, 0x4316F18) == 0x3E5919C and
          rel(b, 0x40FB1A8) == 0x3EB56AD, "tagged and opaque types")
    for at in (0x3E591D7, 0x3EB56EC):
        check(b[at] == 2 and rel(b, at+1) == 0x4A394D8 and b[at+5:at+10] == b"yyQPG",
              "empty symbolic expression")
        b[at:at+10] = b"\x01" + struct.pack("<i", DESC-at-1) + b"ySimG"


def block(b, group):
    """Return the offsets and up to 16 length-prefixed entries of a group."""
    start = POOL + word(b, BLOCKS + group*4)
    end = POOL + (word(b, BLOCKS + group*4+4) if (group+1)*16 < COUNT else word(b, 0x3B79E98))
    check(POOL <= start < end <= 0x3B72E6A, "compressed group")
    cursor = start
    out = {}
    for key in range(group*16, min((group+1)*16, COUNT)):
        size = 0
        for shift in range(0, 32, 7):
            check(cursor < end, "record length")
            v = b[cursor]
            cursor += 1
            size |= (v & 127) << shift
            if v < 128:
                break
        else:
            raise ValueError("Corrupt indexed type")
        check(cursor + size <= end, "record size")
        out[key] = bytes(b[cursor:cursor+size])
        cursor += size
    return start, end, out


def shrink_pool(b, mapping):
    """Modify records within a group. Keep keys and all group offsets fixed."""
    for group in sorted({k//16 for k in mapping}):
        start, end, items = block(b, group)
        out = bytearray()
        for key, data in items.items():
            if key in mapping:
                old, new = mapping[key]
                check(data == old, f"record {key:#x}")
                data = new
            size = len(data)
            while size >= 128:
                out.append(128 | (size & 127))
                size >>= 7
            out.append(size)
            out += data
        check(len(out) <= end-start, f"group {group:#x} overflow")
        b[start:end] = out.ljust(end-start, b"\0")
        check(block(b, group)[2] == {k: mapping.get(k, (v, v))[1] for k, v in items.items()},
              "record round-trip")


PLOT_NAMES = {
    2644: ("_$s6Charts12BuilderTupleVMn", "_$s11GPTCompat166CCPlotVMn"),
    **{i: ("_$s6Charts12BuilderTupleVyxxQp_QPGAA" + proto + "AARvzAaERzlMc",
           "_$s11GPTCompat166CCPlotVyxG6Charts" + proto + "AAMc")
       for i, proto in enumerate(("11AxisContent", "12ChartContent", "8AxisMark"), 8901)},
}


def plot_bindings(b, imports, table, strings, compat):
    # ChartContent, AxisContent and AxisMark now consume a single Elements
    # tuple. Keep the descriptor and all its witnesses together. Each name
    # has its own string range; never overwrite a shared suffix.
    offsets = [word(b, table+i*4) >> 9 for i in range(len(imports))]
    for idx, (old, new) in PLOT_NAMES.items():
        start = offsets[idx]
        pos = strings + start
        check(imports[idx] == [compat, 1, old] and len(new) <= len(old) and
              b[pos-1:pos+len(old)+1] == b"\0" + old.encode() + b"\0" and
              sum(start <= x < start+len(old) for x in offsets) == 1, "chart binding")
        b[pos:pos+len(old)] = new.encode().ljust(len(old), b"\0")
        # All four replacements are required device-library exports.
        struct.pack_into("<I", b, table+idx*4, (start << 9) | compat)
        imports[idx] = [compat, 0, new]


def adapt(b, log, imports, table, strings, compat):
    from claude_packs import query_pool

    check(word(b, 0x3B79E9C) == COUNT and word(b, 0x3B79E94) == 0x17aa, "indexed pool")
    check(word(b, 0x4A50660) == 0x2b9d and imports[0x2b9d] == [compat, 0, "_swift_getGenericMetadata"],
          "generic metadata stub destination")
    # A compressed reference operand can itself spell 'QP'. Pin the
    # reviewed length-prefixed inputs before replacing any such sequence.
    inputs = [block(b, k//16)[2][k] for k in (*EMPTY, *PLOTS)] + [b[0x3EB4E56:0x3EB4F13]]
    digest = hashlib.sha256(b"".join(struct.pack("<I", len(s)) + s for s in inputs))
    check(digest.hexdigest() == "d5a236caf47c680052c37538e3ec49a2a6b8b90f6f6eb99d7d3c7c8e0b1e949a",
          "reviewed empty and chart names")
    empty_descriptor(b)
    changes = {}
    for key in EMPTY:
        old = block(b, key//16)[2][key]
        check(old.count(b"\x0b\x35\x88yyQPG") == 1, "indexed empty pack")
        changes[key] = old, old.replace(b"\x0b\x35\x88yyQPG", b"\x0b\x6c\x56ySimG")
    for key in PLOTS:
        old = block(b, key//16)[2][key]
        check(old.count(b"\xe4\x08y") == 1 and old.count(b"QPG") == (2 if key == 0x128A8 else 1),
              "indexed chart builder")
        # Pairs through eight-element builders already contain Swift's
        # first-element separator. 't' closes a tuple, 'QP' closed a pack.
        changes[key] = old, old.replace(b"QPG", b"tG")
    check(rel(b, 0x3EB4E64) == 0x4A4B2B8 and word(b, 0x4A4B2B8) == word(b, 0x49A4770) == 2644
          and b[0x3EB4F07:0x3EB4F13] == b"QPG5markstG\0",
          "chart capture")
    b[0x3EB4F07:0x3EB4F13] = b"tG5markstG\0\0"
    plot_bindings(b, imports, table, strings, compat)
    query = query_pool(b)
    check(not (changes.keys() & query.keys()), "overlapping indexed types")
    changes.update(query)
    shrink_pool(b, changes)
    log.append(f"Claude: 2+4 empty packs, 1+25 chart tuples, {len(query)} query names")
