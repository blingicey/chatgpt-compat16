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
                self.assertIn("no search path", result.stderr)
                return None
            return out.read_bytes(), report.read_text(encoding="utf8")

    def test_room_for_signing_tools(self):
        data, report = self.patch(2, 15304)
        self.assertEqual(program_header.check_program(data), (4, 15360))
        self.assertIn("3 commands / 15304 bytes -> 4 commands / 15360 bytes", report)
        self.assertNotIn("search path", report)

    def test_no_room_and_no_search_path(self):
        self.assertIsNone(self.patch(2, 15312))

    def test_overflow(self):
        with self.assertRaisesRegex(ValueError, "16576 bytes exceeds 16384"):
            program_header.check_program(fixture(2, 16576))

    def test_make_room(self):
        def command(kind, path, versions=(2, 0x10203, 0x10000)):
            name = path.encode() + b"\0"
            size = (24 + len(name) + 7) & ~7
            return (struct.pack("<6I", kind, size, 24, *versions) + name).ljust(size, b"\0")

        def parse(data):
            count, end = program_header.check_program(data)
            out, off = [], 32
            for _ in range(count):
                kind, size = struct.unpack_from("<II", data, off)
                raw = bytes(data[off:off + size]); at = struct.unpack_from("<I", raw, 8)[0]
                name = raw[at:].split(b"\0")[0].decode()
                out.append((kind, name, raw[12:24] if at == 24 else b""))
                off += size
            return out, end

        fw = lambda i: f"{program_header.FRAMEWORKS}/Example{i:02}.framework/Example{i:02}"
        paths = [(0x80000018 if i % 7 == 0 else 0xc, fw(i)) for i in range(176)] + [(0xc, "/usr/lib/libobjc.A.dylib"), (0xc, "@rpath/a.dylib")]
        rpath = lambda path: struct.pack("<III", 0x8000001c, 40, 12) + path.encode().ljust(28, b"\0")
        for roots, fits in ((["/usr/lib/swift", program_header.FRAMEWORKS], True), (["/usr/lib/swift"], False)):
            body = b"".join(command(*p) for p in paths) + b"".join(rpath(r) for r in roots)
            data = bytearray(32768)
            struct.pack_into("<6I", data, 0, 0xfeedfacf, 0x100000c, 0, 2, len(paths) + len(roots), len(body))
            data[32:32 + len(body)] = body
            self.assertGreater(32 + len(body) + program_header.ROOM, program_header.LIMIT)
            before = bytes(data)
            if not fits:
                with self.assertRaisesRegex(ValueError, "no search path"):
                    program_header.make_room(data)
                self.assertEqual(before, bytes(data))
                continue
            old, _ = parse(data)
            self.assertEqual(program_header.make_room(data), 150)       # the weak ones keep their full names
            new, end = parse(data)
            self.assertEqual([(k, n.replace(program_header.FRAMEWORKS, "@rpath") if k == 0xc else n, v) for k, n, v in old], new)
            self.assertFalse(any(data[end:]))
            self.assertEqual(program_header.make_room(data), 0)
            count, more = program_header.add_library(data, "@executable_path/tool.dylib")
            self.assertEqual((count, more), (len(new) + 1, end + 56))

    def test_no_room_from_a_name_the_app_uses(self):
        names = [f"{program_header.FRAMEWORKS}/Example{i:03}.framework/Example{i:03}" for i in range(180)]
        names.append("@rpath/Example007.framework/Example007")
        body = b"".join((struct.pack("<6I", 0xc, 88, 24, 2, 0, 0) + n.encode()).ljust(88, b"\0") for n in names)
        body += struct.pack("<III", 0x8000001c, 40, 12) + program_header.FRAMEWORKS.encode().ljust(28, b"\0")
        data = bytearray(32768)
        struct.pack_into("<6I", data, 0, 0xfeedfacf, 0x100000c, 0, 2, len(names) + 1, len(body))
        data[32:32 + len(body)] = body
        with self.assertRaisesRegex(ValueError, "own.*Example007"):
            program_header.make_room(data)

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
