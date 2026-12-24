import io
import struct
import unittest
from contextlib import redirect_stdout

from tools.abi_context import report
from tools.sim_evidence import evidence


class EvidenceTests(unittest.TestCase):
    def test_omit_payload(self):
        rows = [
            "unrelated trace\n", "[GPTCompat16][vd] details\n",
            "[route] https://example.test/x?q=demo\n", "[route] authorization: demo\n",
            "[GPTCompat16] marker 00000000-1111-2222-3333-444444444444\n",
        ]
        self.assertEqual(list(evidence(rows, 'stderr.txt')), [
            "[route] https://example.test/x\n", "[GPTCompat16] marker <uuid>\n"
        ])

    def test_sdk_import_reference(self):
        # A minimal synthetic image with one call to a Swift runtime import.
        image = bytearray(2048)
        def pack(off, *values):
            struct.pack_into("<" + "I" * len(values), image, off, *values)
        pack(0, 0xfeedfacf, 0x100000c, 0, 0, 3)
        pack(32, 25, 152)
        image[40:46] = b'__TEXT'
        pack(32+64, 1)
        pack(104+32, 1024, 0, 12, 0)
        pack(104+64, 8, 0, 12)
        pack(184, 2, 24, 1100, 1, 1300, 100)
        pack(208, 11, 80)
        pack(208+56, 1200, 1)
        image[1300:1314] = b'_swift_retain\0'
        pack(764, 0x94000000 | ((1024 - 764) >> 2))
        result = io.StringIO()
        with redirect_stdout(result):
            report(image, [768])
        self.assertIn("-0x4 _swift_retain", result.getvalue())
