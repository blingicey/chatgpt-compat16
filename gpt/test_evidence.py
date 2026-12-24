import io
import struct
import unittest
from contextlib import redirect_stdout

from tools.abi_context import report
from tools.sim_evidence import evidence
from tools.survey_report import verify_totals


class EvidenceTests(unittest.TestCase):
    def test_survey_counts(self):
        summary = []
        rows = ["S2\tMAIN\t1\tNULLRESULT\tdemo\tstage=resolve"]
        for index in range(6):
            results = "2\t1\t1" if index == 2 else "1\t1\t0"
            for key, image in ((index, "MAIN"), ("total", "*")):
                summary.append(f"{key}\tS{index}\t{image}\t{results}\t0\t0\t0\t0\t17")
        self.assertEqual(verify_totals(summary, rows), [])
        self.assertTrue(verify_totals(summary, []))
        self.assertTrue(verify_totals(summary[:-1], rows))
        self.assertTrue(verify_totals(summary[1:], rows))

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
