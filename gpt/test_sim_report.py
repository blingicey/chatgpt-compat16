from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from tools.sim_report import verify


class TestSimReport(TestCase):
    def test_inventory_must_be_reviewed(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text("1 0 UIKitApplication:com.openai.chat[aa][bb]\n")
            (p/"screen.png").touch()
            (p/"objc_gap.txt").write_text("STRONG-MISSING=0\n")
            (p/"objc_smoke.txt").write_text("PASS image.range\n")
            env = {"CC_OBJC_INV": "1"}
            self.assertTrue(verify(p, env)[1])
            (p/"objc_verify.txt").write_text("unreviewed gaps=0\ninventory or ABI errors=0\n")
            self.assertEqual(verify(p, env)[1], [])
            (p/"objc_verify.txt").write_text("unreviewed gaps=1\ninventory or ABI errors=0\n")
            self.assertTrue(verify(p, env)[1])

    def test_requires_process_and_checks(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            env = {"CC_SELFTEST": "scroll", "CC_SAFETY_TEST": "1", "CC_OBSTEST": "1s"}
            self.assertTrue(verify(p, env)[1])
            (p/"running.txt").write_text("111\t0\tUIKitApplication:com.openai.chat[aa][bb]\n")
            (p/"screen.png").touch()
            (p/"selftest_scroll.txt").write_text("[test] PASS x true\n[test] DONE scroll pass=1 fail=0\n")
            (p/"safety_test.txt").write_text("PASS kvc\nDONE safety pass=1 fail=0\n")
            (p/"obstest.txt").write_text("mode=1 done PASS direct=1\nPASS stream bytes=123\n")
            self.assertEqual(verify(p, env)[1], [])
            (p/"safety_test.txt").write_text("FAIL kvc\nDONE safety pass=1 fail=0\n")
            self.assertTrue(verify(p, env)[1])
            (p/"safety_test.txt").write_text("PASS kvc\n")
            self.assertTrue(verify(p, env)[1])
            (p/"safety_test.txt").write_text("PASS kvc\nDONE safety pass=1 fail=0\n")
            script = {"CC_ROUTE": "1", "CC_ROUTE_SCRIPT": "wait:Skip@25"}
            self.assertTrue(verify(p, script)[1])
            (p/"route.txt").write_text("[wait] 'Skip' TIMEOUT after 25 s\n[script] done\n")
            self.assertTrue(verify(p, script)[1])
            (p/"route.txt").write_text("[wait] 'Skip' found after 10 s\n[script] done\n")
            self.assertEqual(verify(p, script)[1], [])
            (p/"crash_summary.txt").write_text("fatal")
            self.assertTrue(verify(p, env)[1])
