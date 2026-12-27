"""Regressions for the profile-specific simulator inventory."""
from pathlib import Path
import tempfile
import unittest

from tools import app_profile, objc_gap


class InventoryProfileTests(unittest.TestCase):
    def test_player_review_scope(self):
        manifest = app_profile.ROOT / "apps/chatgpt342/data/objc_candidates.tsv"
        row = ['M', 'AVSampleBufferDisplayLayer', '-', 'isReadyForDisplay', '17.4',
               'rt', 'class member', 'B16@0:8', 'c']
        review = objc_gap.reviewed_player_selector
        self.assertTrue(review(manifest, row))
        self.assertFalse(review(app_profile.ROOT / "apps/chatgpt328/data/objc_candidates.tsv", row))
        for index in range(len(row)):
            with self.subTest(index=index):
                changed = row.copy()
                changed[index] += "x"
                self.assertFalse(review(manifest, changed))

    def test_rebuild_328(self):
        data = app_profile.ROOT / "apps/chatgpt328/data"
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder, "ObjCInventoryData.inc")
            objc_gap.cmd_inc([data / "objc_candidates.tsv", data / "objc_app_objc.tsv", path])
            self.assertEqual(path.read_text(encoding="utf8"),
                             (app_profile.ROOT / "shim/ObjCInventoryData.inc").read_text(encoding="utf8"))

    def test_reject_mismatched_profile(self):
        with tempfile.TemporaryDirectory() as folder:
            data, inventory, out = (Path(folder, f) for f in ("data.tsv", "inventory.tsv", "test.inc"))
            data.write_text("K\tExample\tMAIN:W\n", encoding="utf8")
            inventory.write_text("K\tExample\t18.0\tS\t1\tNSObject\tUIKitCore\tMAIN:S\n", encoding="utf8")
            with self.assertRaisesRegex(ValueError, "Class imports"):
                objc_gap.cmd_inc([inventory, data, out])
            inventory.write_text("M\tExample\t-\tmethod\t17.0\trt\tclass member\tv@:\tc\n", encoding="utf8")
            with self.assertRaisesRegex(ValueError, "Selector flags"):
                objc_gap.cmd_inc([inventory, data, out])
            self.assertFalse(out.exists())
