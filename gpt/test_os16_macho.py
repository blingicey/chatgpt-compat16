"""Small synthetic linkedit records. No Mach-O samples are checked in."""
from pathlib import Path
import struct
import unittest

from tools.os16_macho import arm_offset, chained_imports, classic_imports, trie_exports, ARM64, scan


class MachOTests(unittest.TestCase):
    def test_direct_forward_and_renamed(self):
        # 3 children: "_a" has an address, "_b" forwards unchanged, "_c" -> "_z".
        trie = (b"\x00\x03_a\0\x0e_b\0\x12_c\0\x17"
                b"\x02\x00\x10\x00"
                b"\x03\x08\x01\0\x00"
                b"\x05\x08\x02_z\0\x00")
        direct, aliases = trie_exports(trie, [("/A", "S"), ("/B", "W")])
        self.assertEqual(direct, ["_a"])
        self.assertEqual(sorted(aliases), [["_b", "/A", "_b"], ["_c", "/B", "_z"]])

    def test_absolute(self):
        values = {}
        direct, _ = trie_exports(bytes.fromhex('00 01 5f 78 00 06 03 02 85 01 00'), [], values)
        self.assertEqual(direct, ["_x"])
        self.assertEqual(values, {"_x": 133})

    def test_device_static_arrays(self):
        library = Path(__file__).resolve().parents[1] / "build/iphoneos/libGPTCompat16.dylib"
        if not library.exists():
            self.skipTest("requires a device build")
        self.assertEqual(scan(library)["absolute"]["__swiftImmortalRefCount"], 0x80000004ffffffff)

    def test_chained(self):
        for fmt, size in [(1, 4), (2, 8), (3, 16)]:
            bits = 16 if fmt == 3 else 8
            shift = 32 if fmt == 3 else 9
            data = struct.pack("<7I", 0, 0, 28, 28 + 2 * size, 2, fmt, 0)
            data += ((1 << bits) + 1).to_bytes(size, "little")
            data += ((3 << shift) + (1 << bits) - 3).to_bytes(size, "little")
            data += b"_x\0_y\0"
            self.assertEqual(list(chained_imports(data, [("/A", "S")])),
                             [["W", "/A", "_x"], ["S", "-3", "_y"]])

    def test_bind_and_lazy(self):
        stream = b"\x11\x41_x\0\x70\x81\x01\x90\x00\x3e\x40_y\0\xa0\x01\x00"
        self.assertEqual(list(classic_imports(stream, [("/A", "S")])),
                         [["W", "/A", "_x"], ["S", "-2", "_y"]])
        with self.assertRaises(ValueError):
            list(classic_imports(b"\xd0", []))

    def test_universal(self):
        header = struct.pack(">II10I", 0xcafebabe, 2, 0x1000007, 3, 48, 32, 0, ARM64, 0, 80, 32, 0)
        self.assertEqual(arm_offset(header + bytes(32) + b"\xcf\xfa\xed\xfe" + bytes(28)), 80)
        self.assertIsNone(arm_offset(bytes(128)))
