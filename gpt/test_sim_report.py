import os
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from tools.sim_report import verify
from tools.app_profile import profile

BUNDLE_ID = profile()['BUNDLE_ID']


class TestSimReport(TestCase):
    def test_another_app_does_not_count_as_running(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"screen.png").touch()
            (p/"running.txt").write_text(f"1 0 UIKitApplication:{BUNDLE_ID}.extension[aa][bb]\n")
            self.assertIn("app process missing", verify(p, {})[1])

    def test_signed_again_runs_under_its_new_identifier(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"screen.png").touch()
            (p/"running.txt").write_text("1 0 UIKitApplication:org.compat16.resigned[aa][bb]\n")
            self.assertIn("app process missing", verify(p, {})[1])
            self.assertEqual(verify(p, {"CC_RESIGNED_ID": "org.compat16.resigned"})[1], [])
            script = Path(__file__).resolve().parents[1]/"tools/sim_report.py"
            env = {**os.environ, "CC_RESIGNED_ID": "org.compat16.resigned"}
            self.assertEqual(subprocess.run([sys.executable, script, path], env=env, capture_output=True).returncode, 0)

    def test_glyph_grid_and_catalog_are_independent(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text(f"1 0 UIKitApplication:{BUNDLE_ID}[aa][bb]\n")
            for name in ("screen", "glyphs", "color_0", "color_1", "color_2"):
                (p/(name + ".png")).touch()
            env = {"CC_GLYPH": "1", "CC_GLYPH_FULL": "1"}
            prefix = "system-render-equal=1 samples=24\n"
            ok = "nonempty=48/48 logo-centered=2/2\n"
            catalog = "catalog names=505 rendered=4545 missing=0 empty=0 offcenter=0 time=0.011\n"
            for value, passes in (
                (prefix + ok * 4 + catalog, True),
                (prefix + ok + catalog, False),
                (prefix + ok * 4 + catalog.replace("offcenter=0", "offcenter=1"), False),
                (prefix + ok * 4 + catalog.replace("empty=0", "empty=1"), False),
                (prefix + ok.replace("48/48", "16/48") + ok * 3 + catalog, False),
            ):
                (p/"glyph.txt").write_text(value)
                self.assertEqual(not verify(p, env)[1], passes)

    def test_crawler_must_capture_each_screen_and_transition(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text(f"1 0 UIKitApplication:{BUNDLE_ID}[aa][bb]\n")
            (p/"screen.png").touch()
            env = {"CC_CRAWL": "1"}
            log = ("0\tab\tscreen\t1\tlabels=1\n1\tab\taction\tback\n"
                   "1\tab\tedge\tback\tab\n1\tab\tdone\texhausted\n")
            (p/"crawl.log").write_text(log)
            self.assertTrue(verify(p, env)[1])
            (p/"screen_1.png").touch()
            (p/"screen_1.txt").write_text("back")
            self.assertEqual(verify(p, env)[1], [])
            (p/"screen_2.png").touch()
            (p/"screen_2.txt").write_text("close")
            duplicate = log.replace("1\tab\tdone", "1\tbb\tscreen\t2\tlabels=1\n1\tab\tdone")
            for bad in (duplicate, log.replace("edge", "missing"), log.replace("exhausted", "exception"),
                        log + "1\tab\tanomaly\tsolid-window\n", log + "1\tab\tanomaly\tstale-frame\n"):
                (p/"crawl.log").write_text(bad)
                self.assertTrue(verify(p, env)[1])

    def test_inventory_must_be_reviewed(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text(f"1 0 UIKitApplication:{BUNDLE_ID}[aa][bb]\n")
            (p/"screen.png").touch()
            (p/"objc_gap.txt").write_text("STRONG-MISSING=0\nunresolved pairs: 0 of 2 mandatory\n")
            (p/"objc_smoke.txt").write_text("PASS image.range\n")
            env = {"CC_OBJC_INV": "1"}
            self.assertTrue(verify(p, env)[1])
            (p/"objc_verify.txt").write_text("unreviewed gaps=0\ninventory or ABI errors=0\n")
            self.assertEqual(verify(p, env)[1], [])
            (p/"objc_verify.txt").write_text("unreviewed gaps=1\ninventory or ABI errors=0\n")
            self.assertTrue(verify(p, env)[1])

    def test_unexpected_forwarding_across_rotation(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text(f"1 0 UIKitApplication:{BUNDLE_ID}[aa][bb]\n")
            (p/"screen.png").touch()
            (p/"safety_test.txt").write_text("PASS object\nDONE safety pass=1 fail=0\n")
            (p/"GPTCompat16.log").write_text("missing selector -[NSObject cc_missingSafetyScalar]\n")
            env = {"CC_SAFETY_TEST": "1"}
            self.assertEqual(verify(p, env)[1], [])
            self.assertTrue(verify(p, {})[1])
            (p/"GPTCompat16.prev.log").write_text("missing selector -[UIView missingProperty]\n")
            self.assertTrue(verify(p, env)[1])
            (p/"GPTCompat16.prev.log").write_text("fatal signal=11\n")
            self.assertTrue(verify(p, env)[1])

    def test_requires_process_and_checks(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            env = {"CC_SELFTEST": "scroll", "CC_SAFETY_TEST": "1", "CC_OBSTEST": "1s"}
            self.assertTrue(verify(p, env)[1])
            (p/"running.txt").write_text(f"111\t0\tUIKitApplication:{BUNDLE_ID}[aa][bb]\n")
            (p/"screen.png").touch()
            (p/"selftest_scroll.txt").write_text("[test] PASS x true\n[test] DONE scroll pass=1 fail=0\n")
            (p/"safety_test.txt").write_text("PASS kvc\nDONE safety pass=1 fail=0\n")
            (p/"obstest.txt").write_text("mode=1 done PASS direct=1\nPASS stream bytes=123\n")
            self.assertEqual(verify(p, env)[1], [])
            (p/"obstest.txt").write_text("mode=1 done FAIL\nmode=1 done PASS\nPASS stream bytes=123\n")
            self.assertIn("observation mode=1 done reported failure", verify(p, env)[1])
            (p/"obstest.txt").write_text("mode=1 done PASS\nFAIL stream\nPASS stream bytes=123\n")
            self.assertTrue(verify(p, env)[1])
            (p/"obstest.txt").write_text("mode=1 done PASS direct=1\nPASS stream bytes=123\n")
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

    def test_fixture_requires_matching_process_and_each_assertion(self):
        with TemporaryDirectory() as path:
            p = Path(path)
            (p/"running.txt").write_text("1 0 UIKitApplication:org.compat16.fixture[aa][bb]\n")
            (p/"test_host.txt").write_text("standalone simulator scene ready, observation=1\n")
            (p/"screen.png").touch()
            log = p/"selftest_rotation.txt"
            actual = "PASS previous=101 current=40 lines=2\n"
            done = "DONE rotation pass=1 fail=0\n"
            env = {"CC_SELFTEST": "rotation"}
            log.write_text(actual + done)
            self.assertTrue(verify(p, env)[1])
            self.assertEqual(verify(p, env, fixture=True)[1], [])
            for bad in (done, actual + actual + done, "FAIL missing\n" + actual + done,
                        actual + done + done, actual + done + "DONE broken\n"):
                log.write_text(bad)
                self.assertTrue(verify(p, env, fixture=True)[1])
            log.write_text(actual + done)
            (p/"GPTCompat16.prev.log").write_text("missing selector -[UIView missingProperty]\n")
            self.assertTrue(verify(p, env, fixture=True)[1])
            (p/"GPTCompat16.prev.log").write_text("")
            (p/"test_host.txt").write_text("incomplete\n")
            self.assertTrue(verify(p, env, fixture=True)[1])
            (p/"test_host.txt").write_text("observation=1\n")
            (p/"running.txt").write_text("0 0 UIKitApplication:org.compat16.fixture[aa][bb]\n")
            self.assertTrue(verify(p, env, fixture=True)[1])
