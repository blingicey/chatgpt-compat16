"""Translate only the audited 1.261223.19 pack layouts to pre-5.9 Swift."""
import struct


def check(ok, message):
    if not ok:
        raise ValueError("Unexpected Claude pack " + message)


def word(b, at):
    return struct.unpack_from("<I", b, at)[0]


def target(b, at):
    return at + struct.unpack_from("<i", b, at)[0]


def put(b, at, value):
    struct.pack_into("<I", b, at, value)


def move_ref(b, at, delta):
    # Include the low-order indirect bit when rebasing relative references.
    struct.pack_into("<i", b, at, target(b, at + delta) - at)


def lower_conditional(b, start, count):
    # ExactlyOne's Equatable and Hashable implementations both consume
    # the conditional *Hashable* witnesses via the private word at WT[-1].
    check(target(b, start + 4) == 0x4233dfc and word(b, start + 8) == 0 and
          word(b, start + 12) == 0x01030100, "conditional conformance")
    check(word(b, start + 16) == 0xa0 and target(b, start + 20) == 0x3e11b20 and
          word(b, start + 24) & 1, "conditional requirement")
    check(struct.unpack_from("<III", b, start + 28) == (1, 0, count), "conditional shape")
    old = start + 40 + count * 8
    check(struct.unpack_from("<III", b, old) == (0x30000, 0, 0), "generic witness table")
    for i in range(count):
        source = start + 40 + i*8
        check(word(b, source) & 1 and word(b, source+4), "resilient witness")
    put(b, start + 12, 0x30100)
    put(b, start + 16, 0x80)
    put(b, start + 28, count)
    for offset in range(start + 32, old - 8, 4):
        move_ref(b, offset, 8)
    b[old - 8:old + 12] = b[old:old + 12] + bytes(8)


def isolate_empty(b, d, out, requirements, pattern):
    # 5.7 compares non-type keys as witnesses and reads the first word of
    # differing keys. Separate unique descriptors prevent comparison of 0
    # and 6, including in runtime-internal swift_checkMetadataState. Keep the
    # original argument count, offsets, instantiation and completion functions.
    size = 48 + 12*requirements
    check(32 + word(b, 20) <= out and not any(b[out:out+size]), "empty cache space")
    check(not word(b, d+28) and target(b, d+32) == pattern, "empty metadata pattern")
    b[out:out+size] = b[d:d+size]
    refs = [4, 8, 12, 16, 32]
    for i in range(requirements):
        refs.extend([52+12*i, 56+12*i])
    for pos in refs:
        check(word(b, d+pos), "empty descriptor reference")
        move_ref(b, out+pos, d-out)
    if out == 0x7380:
        check(target(b, d+4) == 0x425eed8, "nested empty Item")
        put(b, out+4, (0x7300-out-4) & 0xffffffff)


def isolate_conformance(b):
    src, out = 0x39b4760, 0x7500
    check(32 + word(b, 20) <= out and not any(b[out:out+36]), "empty conformance space")
    check([target(b, src+i) for i in (0, 4, 8)] == [0x42ffdd8, 0x425eed8, 0x4c98620] and
          struct.unpack_from("<4I", b, src+12) == (0x20000, 0x10019, 0, 0), "ChatFeature conformance")
    b[out:out+28] = b[src:src+28]
    move_ref(b, out, src-out)
    move_ref(b, out+8, src-out)
    struct.pack_into("<i", b, out+4, 0x7300-out-4)
    # Single relative ProtocolConformanceRecord, passed as [start,end).
    struct.pack_into("<i", b, out+32, -32)


def lower(b, sec, rows, log):
    # Type name, metadata accessor, number of requirements, key count.
    values = {
        0x425eed8: ("ChatFeatures", 0x31a7c0, 3, 5),
        0x425ef50: ("Item", 0x579df0, 3, 5),
        0x4233dfc: ("ExactlyOne", 0x57caf0, 0, 2),
    }
    expected = {d: v[0] for d, v in values.items()}
    expected[0x425f138] = "QueryPackCursor"
    check(rows == expected, "profile")
    for d, (name, accessor, requirements, keys) in values.items():
        end = d + 48 + 12 * requirements
        check(sec and sec[3] <= d and end + 4 + (keys-1)*8 <= sec[3] + sec[2], "section")
        at = target(b, d+8)
        check(word(b, d) == 0xd1 and b[at:at+len(name)+1] == name.encode() + b"\0" and
              target(b, d+12) == accessor and word(b, d+24) == keys + 2, "type " + name)
        check(struct.unpack_from("<4HB", b, d+36) == (1, requirements, keys, 1, 0x81),
              "generic header " + name)
        check(word(b, end) == 0x10000 + keys-1, "shape " + name)
        for j in range(keys-1):
            check(word(b, end+4+j*8) == ((j+1) << 16) + int(j != 0) and
                  word(b, end+8+j*8) == 0, "shape index")
        for j in range(requirements):
            pos = d + 48 + j*12
            check(word(b, pos) == 0xa0, "requirement")
            put(b, pos, 0x80)
        # Preserve every key. Do not walk the first (length) as a type.
        struct.pack_into("<HB", b, d+42, 0, 0)
        log.append(f"pack {name} +{d:#x}: keep {keys} keys, skip shape in type checks")
    isolate_empty(b, 0x425eed8, 0x7300, 3, 0x39b48a8)
    isolate_empty(b, 0x425ef50, 0x7380, 3, 0x39b48b8)
    isolate_empty(b, 0x4233dfc, 0x7400, 0, 0x39b4938)
    # The two six-element ExactlyOne arguments can also have a common
    # prefix. Keep Destination on its original (conditionally Hashable)
    # descriptor and give Action a separate cache with the same pattern.
    isolate_empty(b, 0x4233dfc, 0x7480, 0, 0x39b4938)
    # Dynamic Hashable discovery must never decode the count (6) as a
    # scalar type. Give just this Destination vector a nominal identity
    # to which the shim can register the complete concrete witnesses.
    isolate_empty(b, 0x4233dfc, 0x7580, 0, 0x39b4938)
    log.append("separate pack caches for empty, Action and Destination, original patterns and lengths")
    # The legacy demangler looks up ChatFeature dynamically for the empty
    # argument to SettingsFlow. Reuse the protocol, template and generic
    # witness instantiation flags, replacing just the nominal descriptor.
    isolate_conformance(b)
    lower_query(b, 0x425f138, log)
    lower_conditional(b, 0x3f3ce28, 1)
    lower_conditional(b, 0x3f83510, 4)
    log.append("ExactlyOne: remove conditional pack rows, rebase 1+4 resilient witnesses")


def lower_query(b, d, log):
    # A scalar QueryOutput or tuple of QueryOutputs is the superclass
    # argument. Preserve both array positions and move the pack length
    # after them. The superclass owns words 0..23, the subclass 24..27.
    check(d == 0x425f138 and word(b,d) == 0x400000d0 and
          target(b,d+12) == 0x18574 and target(b,d+20) == 0x3e4f09c and
          target(b,d+48) == 0x399c1b8 and target(b,0x399c1bc) == 0x545524,
          "QueryPackCursor class")
    check(struct.unpack_from("<5I", b, d+24) == (3,27,3,0,27) and
          struct.unpack_from("<4HB", b, d+52) == (1,1,3,1,0x81) and
          word(b,d+64) == 0xa0 and target(b,d+72) == 0x4930fb1,
          "QueryPackCursor class layout")
    check(struct.unpack_from("<6I", b, d+76) == (0x10002,0x10000,0,0x20001,0,2),
          "query shape and override count")
    check(tuple(target(b,d+j) for j in range(100,124,4)) ==
          (0x425fa40,0x425fab8,0x15a788,0x425fa40,0x425fac0,0xd4af0), "query overrides")
    check(word(b,0x425fa5c) == 24 and target(b,0x3e4f09d) == 0x425fa40 and
          b[0x3e4f0b4:0x3e4f0bd] == b"QzxQp_tG\0", "query superclass")
    # Move the original overrides into the space freed by dropping the
    # pack requirement and shape. Keep the class's inherited VTable intact.
    put(b, d+28, 28)
    put(b, d+32, 4)
    put(b, d+40, 28)
    struct.pack_into("<4HI", b, d+52, 1, 0, 4, 0, 0x80)
    put(b, d+64, 2)
    for pos in range(d+68, d+92, 4):
        move_ref(b, pos, 32)
    # QueryCursor<x>. Place it past the shortened override table rather
    # than overwriting the original, possibly shared type name.
    name = d+92
    b[name:d+124] = bytes(32)
    struct.pack_into("<Bi4s", b, name, 1, 0x425fa40-name-1, b"yxG\0")
    put(b, d+20, name-d-20)
    # The class has no fields. Still advance the end pointer passed to the
    # class initializer, and the two loads of the size used by 'next'.
    for site, original, add in ((0x54553c,0x91036004,8<<10),
                                (0xd4b20,0xf9406197,3<<10),
                                (0xd4c94,0xf9406108,3<<10)):
        check(word(b,site) == original, "query metadata access")
        put(b, site, original + add)
    log.append("QueryPackCursor: scalar superclass argument, 4 keys, 2 overrides, shape at word 27")


def query_pool(b):
    from claude_empty import block
    # A single ordinary type argument lets the legacy decoder resolve
    # the elements. The real accessor creates the class and its four keys.
    check(target(b, 0x469f7a4) == 0x425f138, "query descriptor index")
    # Only the scalar signature is exposed to the legacy name decoder.
    # All invocations use the original class accessor, which supplies the
    # actual class descriptor to the generic entry point.
    desc = 0x7200
    check(32 + word(b, 20) <= desc and not any(b[desc:desc+64]), "query descriptor space")
    struct.pack_into("<Iiii5I4HB", b, desc, 0xd1, 0x432491c-desc-4, 40, 0x18574-desc-12,
                     0, 0, 0, 0, 0, 1, 0, 1, 0, 0x80)
    b[desc+48:desc+61] = b"CCQueryShape\0"
    mapping = {}
    for key, count, size in (
        (0x3a42, 1, 11), (0x3a75, 1, 10), (0x3ae6, 2, 72), (0x3b1d, 2, 13),
        (0x3bf6, 3, 97), (0x139e5, 4, 16), (0x13a2d, 5, 18), (0x13a31, 4, 16),
    ):
        old = block(b, key//16)[2][key]
        check(len(old) == size and old.startswith(b"\x0b\x35\x8dy") and
              old.count(b"QP") == 1 and old.endswith(b"G"), "query record")
        fields, suffix = old[4:].split(b"QP")
        # Two structured queries additionally encode explicit pack
        # conformances. Re-evaluate their requirements for each element.
        check(suffix == b"G" or (suffix.startswith(b"AD") and suffix.endswith(b"HXg_G")),
              "query conformance")
        if count == 1:
            check(fields.endswith(b"_"), "query singleton")
            fields = fields[:-1]
        else:
            check(b"_" in fields, "query tuple")
            fields += b"t"
        mapping[key] = old, b"\x0b\x6c\x57y" + fields + b"G"
    return mapping
