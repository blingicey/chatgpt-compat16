"""Synthetic program and framework checks. No app, SDK, network or signing needed."""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

from tools import app_profile, program_header


def fixture(kind, end):
    # Minimal input for patch_bin with room for commands before __text and
    # no chained imports. A single compat LC will add exactly 56 bytes.
    b = bytearray(33000)
    put = lambda at, *words: struct.pack_into("<" + "I"*len(words), b, at, *words)
    put(0, 0xfeedfacf, 0x100000c, 0, kind, 3, end - 32)
    put(32, 0x19, 152)
    b[40:46] = b"__TEXT"
    put(96, 1)
    put(152, 32768)
    put(184, 0x80000034, 16, 32800, 32)
    put(32800, 0, 28, 32, 32, 0, 1, 0, 0)
    put(200, 0x8000001c, end - 200, 12)
    return b


class HeaderTests(unittest.TestCase):
    def patch(self, kind, end):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            src, out, report, empty = [folder / s for s in ("source", "out", "report", "empty")]
            src.write_bytes(fixture(kind, end))
            empty.touch()
            result = subprocess.run([sys.executable, "-O", app_profile.ROOT / "tools/patch_bin.py",
                                     src, out, empty, empty, "--report", report], capture_output=True, text=True)
            if result.returncode:
                self.assertFalse(out.exists() or report.exists())
                self.assertIn("exceeds 16384", result.stderr)
                return None
            return out.read_bytes(), report.read_text(encoding="utf8")

    def test_exact_limit(self):
        data, report = self.patch(2, 16328)
        self.assertEqual(program_header.check_program(data), (4, 16384))
        self.assertIn("3 commands / 16328 bytes -> 4 commands / 16384 bytes", report)

    def test_overflow_after_append(self):
        self.assertIsNone(self.patch(2, 16336))
        with self.assertRaisesRegex(ValueError, "16576 bytes exceeds 16384"):
            program_header.check_program(fixture(2, 16576))

    def test_large_framework_not_a_program(self):
        data, report = self.patch(6, 17000)
        self.assertNotIn("MH_EXECUTE", report)
        with self.assertRaisesRegex(ValueError, "MH_EXECUTE"):
            program_header.check_program(data)

    def test_invalid_program(self):
        data = fixture(2, 16256)
        for at, value in ((16, 2), (16, 4), (20, 64), (36, 0), (36, 151)):
            with self.subTest(at=at, value=value), self.assertRaises(ValueError):
                bad = data.copy()
                struct.pack_into("<I", bad, at, value)
                program_header.check_program(bad)

    def test_reuse_rejects_live_sources_even_if_weak(self):
        from tools.claude_header import SLOTS, reuse

        # A compact load list with the same five ordinal numbers, and
        # provisional entries 125..129. The low byte alone must change.
        slots = {index: suffix for index, suffix, _ in SLOTS}
        paths = [path for _, _, path in SLOTS]
        b = bytearray(32)
        struct.pack_into("<I", b, 16, 125)
        for index in range(1, 125):
            source = "/usr/lib/swift/libswift" + slots.get(index, "Other") + ".dylib"
            b.extend((struct.pack("<6I", 0x80000018, 72, 24, 0, 0, 0) + source.encode()).ljust(72, b"\0"))
        b.extend(struct.pack("<4I", 0x80000034, 16, len(b) + 16, 52))
        b.extend(struct.pack("<7I", 0, 0, 28, 52, 6, 1, 0))
        start = len(b)
        b.extend(struct.pack("<6I", 125, 126, 127, 128, 0x381, 1))
        command = lambda path, size: bytes(size)
        for source in slots:
            for weak in (0, 0x100):
                with self.subTest(source=source, weak=weak), self.assertRaisesRegex(ValueError, "Live source"):
                    changed = b.copy()
                    struct.pack_into("<I", changed, start + 20, source | weak)
                    reuse(changed, start, 6, paths, command)
        reuse(b, start, 6, paths, command)
        self.assertEqual(struct.unpack_from("<6I", b, start), (114, 121, 122, 123, 0x37c, 1))
