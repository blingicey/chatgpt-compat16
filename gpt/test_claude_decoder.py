"""Synthetic override records and ARM64 operations, without an app fixture."""
import struct
import unittest
from unittest.mock import patch

from tools import claude_decoder as decoder


class Sparse(dict):
    """Keep only touched bytes. Address gaps do not allocate any memory."""
    def __getitem__(self, span):
        return bytes(self.get(i, 0) for i in range(span.start, span.stop))

    def __setitem__(self, span, raw):
        assert len(raw) == span.stop - span.start
        self.update(zip(range(span.start, span.stop), raw))

    @staticmethod
    def unpack_from(fmt, b, offset):
        return struct.unpack(fmt, b[offset:offset + struct.calcsize(fmt)])

    @staticmethod
    def pack_into(fmt, b, offset, *values):
        b[offset:offset + struct.calcsize(fmt)] = struct.pack(fmt, *values)

    def word(self, offset, value):
        self.pack_into("<I", self, offset, value & 0xffffffff)

    def relative(self, offset):
        return offset + self.unpack_from("<i", self, offset)[0]

    def load(self, site, slot, register):
        # Generate ADRP + LDR for a register and a synthetic GOT slot.
        pages = (slot >> 12) - (site >> 12)
        self.word(site, 0x90000000 | (pages & 3) << 29 | (pages >> 2) << 5 | register)
        self.word(site + 4, 0xf9400000 | (slot % 4096 // 8) << 10 | register << 5 | register)


DESC, TABLE, COMPAT = 0x80, 0x800, 7
COUNT = DESC + 60
CALL, STUB = 0x16bbb60, 0x391b584
BASE = 1 << 32


def fixture():
    # Only required slots have pinned offsets. All other storage, import
    # indices and the class location are arbitrary for this test.
    data = Sparse()
    imports = [[COMPAT, 1, decoder.METHOD], [COMPAT, 0, decoder.THUNK],
               [1, 0, decoder.BASE + "Mn"], [1, 0, decoder.DECODE],
               [1, 0, decoder.INIT], [1, 0, decoder.BASE + "Mu"]]
    slots = [0x4962ae0, 0x4a46520, 0x1000, 0x1010, 0x1020, 0x4a46568]
    binds = {BASE + slot: i for i, slot in enumerate(slots)}
    binds[BASE + 0x4a46528] = 0
    data.word(TABLE, COMPAT | 1 << 8)
    data.word(TABLE + 4, COMPAT | 123 << 9)
    data.word(DESC, 0x62010050)
    data.word(DESC + 8, 0x500 - DESC - 8)
    data[0x500:0x510] = b"TapeJSONDecoder\0"
    data.word(COUNT, 3)
    for i, (method, implementation) in enumerate([(3, 0x362ea8), (0, 0x16bbac0), (4, 0x2a78118)]):
        row = COUNT + 4 + 12*i
        data.word(row, slots[2] + 1 - row)
        data.word(row + 4, slots[method] + 1 - row - 4)
        data.word(row + 8, implementation - row - 8)
    data.word(COUNT + 40, 0x4cc0f50 - COUNT - 40)
    data.load(CALL, 0x4a46528, 1)
    data.word(CALL + 8, 0x94000000 | (STUB - CALL - 8) // 4)  # BL
    data.word(CALL + 12, 0xaa0003e0 | 9)  # MOV x9,x0
    data.word(CALL + 40, 0xd63f0000 | 9 << 5)  # BLR x9
    data.load(STUB, slots[5], 16)
    data.word(STUB + 8, 0xd61f0000 | 16 << 5)  # BR x16
    return data, binds, imports


@patch.object(decoder, "struct", Sparse)
class DecoderTests(unittest.TestCase):
    def adapt(self, data, binds, imports):
        return decoder.adapt(data, [hex(DESC), hex(CALL)], binds, imports, TABLE, COMPAT)

    def test_keep_two_overrides_and_use_strong_thunk(self):
        data, binds, imports = fixture()
        before = Sparse(data)
        result = self.adapt(data, binds, imports)
        self.assertIn("Tq -> strong Tj", result)
        self.assertEqual(data.unpack_from("<I", data, COUNT), (2,))
        for offset in (4, 8, 12, 16, 20, 24, 28):
            old = offset if offset < 16 else offset + 12
            self.assertEqual(data.relative(COUNT + offset), before.relative(COUNT + old))
        self.assertEqual(data[COUNT + 32:COUNT + 44], bytes(12))
        self.assertEqual(imports[0], [COMPAT, 0, decoder.THUNK])
        self.assertEqual(data[TABLE:TABLE + 4], before[TABLE + 4:TABLE + 8])
        self.assertEqual(data.unpack_from("<I", data, CALL + 8), (0xaa0103e0,))
        self.assertEqual(data[CALL:CALL + 8], before[CALL:CALL + 8])
        self.assertEqual(data[CALL + 12:CALL + 44], before[CALL + 12:CALL + 44])

    def test_reject_changed_layout_before_writing(self):
        for at, value, reason in [
            (DESC, 0, "class"), (COUNT, 2, "override count"),
            (COUNT + 20, 0x1011 - COUNT - 20, "method"),
            (COUNT + 40, 0, "trailing pointer"), (CALL, 0, "lookup load"),
            (CALL + 8, 0, "lookup stub"), (CALL + 40, 0, "indirect call"),
        ]:
            with self.subTest(reason=reason):
                data, binds, imports = fixture()
                data.word(at, value)
                before = dict(data)
                with self.assertRaisesRegex(ValueError, reason):
                    self.adapt(data, binds, imports)
                self.assertEqual(data, before)
                self.assertEqual(imports[0], [COMPAT, 1, decoder.METHOD])

    def test_reject_additional_descriptor_use_or_weak_thunk(self):
        data, binds, imports = fixture()
        with self.assertRaisesRegex(ValueError, "bindings"):
            self.adapt(data, {**binds, BASE + 0x2000: 0}, imports)
        imports[1][1] = 1
        with self.assertRaisesRegex(ValueError, "imports"):
            self.adapt(data, binds, imports)
