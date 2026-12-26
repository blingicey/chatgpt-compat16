"""Offline profile contract and shared-library regression checks."""
import os
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

from tools import app_profile as profiles


class ProfileTests(unittest.TestCase):
    def test_default(self):
        with patch.dict(os.environ, {"APP": ""}):
            cfg = profiles.profile()
            self.assertEqual(cfg["APP"], "chatgpt328")
            self.assertEqual(cfg["ASSET_TAG"], "orig")
            self.assertEqual(cfg["APP_DATA"], "apps/chatgpt328/data")
            self.assertEqual(profiles.binaries(cfg)["MAIN"], cfg["EXE"])

    def test_reports(self):
        files = set()
        for path in (profiles.ROOT / "apps").glob("*/app.env"):
            cfg = profiles.profile(path.parent.name)
            folder = profiles.ROOT / cfg["APP_DATA"]
            for key in profiles.binaries(cfg):
                for kind in ("genuine", "relocated"):
                    self.assertTrue((folder / f"{kind}_{key}.tsv").is_file(), key)
                files.add(folder / f"report_{key}.txt")
        self.assertEqual(files, set(profiles.reports()))

    def test_second_app(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(profiles, "ROOT", Path(tmp)):
            for name in ("first", "second"):
                folder = Path(tmp, "apps", name)
                (folder / "data").mkdir(parents=True)
                (folder / "app.env").write_text(
                    f"APP_ID={name}\nBUNDLE=Demo.app\nEXE=Demo\nBUNDLE_ID=org.demo\n"
                    'ASSET_TAG=demo-12.0\nBINARIES="ONE=Demo LIB=Frameworks/lib.dylib"\n')
                (folder / "data/report_ONE.txt").write_text("F\t_shared\n")
            with patch.dict(os.environ, {"APP": "second"}):
                self.assertEqual(profiles.profile()["APP_ID"], "second")
                self.assertEqual(profiles.binaries(profiles.profile())["LIB"], "Frameworks/lib.dylib")
                self.assertEqual(len(profiles.reports()), 2)

    def test_invalid(self):
        for app in ("../x", "x/y", "x$(date)", "x\\y", "."):
            with self.assertRaises(ValueError):
                profiles.profile(app)
        for target in ("MAIN=Demo X=../x", "A=/Demo", "A=Demo A=z", "X=Other"):
            with self.assertRaises(ValueError):
                profiles.binaries(dict(EXE="Demo", BINARIES=target))

    def test_16_2_profiles(self):
        from gpt.check_342 import targets
        from tools.symkind import kind

        # Match both reviewed floors even when the other profile would cover a
        # missing entry in the shared build. The 342 XPLAT no longer uses retain_x10.
        self.assertEqual(kind('_UIAccessibilityTraitToggleButton'), 'data')
        self.assertEqual(kind('_$ss8IterableTL'), 'data')
        self.assertEqual(kind('__swiftImmortalRefCount'), 'data')
        for app, expected, arc in (
            ('chatgpt328', 844, [28, 45, 31, 0, 20]),
            ('chatgpt342', 897, [28, 45, 30, 0, 20]),
        ):
            cfg = profiles.profile(app)
            folder = profiles.ROOT / cfg["APP_DATA"]
            self.assertEqual(len(targets(app)[0]), expected)
            for key, count in zip(('MAIN', 'CGF', 'XPLAT', 'EXP', 'FIN'), arc):
                with self.subTest(app=app, key=key):
                    source = (folder / f"genuine_{key}.tsv").read_text(encoding="utf-8-sig")
                    report = (folder / f"report_{key}.txt").read_text(encoding="utf8").splitlines()
                    names = re.findall(r"^S\tlibswiftCore\.dylib\t\t(__swiftImmortalRefCount|_swift_(?:retain|release)_x\d+)$",
                                       source, re.M)
                    self.assertEqual(len(set(names)), count)
                    self.assertEqual("__swiftImmortalRefCount" in names, count > 0)
                    for name in names:
                        tag = "D" if name == "__swiftImmortalRefCount" else "F"
                        self.assertIn(f"{tag}\t{name}", report)

    def test_device_purchase_intent(self):
        d = profiles.ROOT / "build/iphoneos"
        if not (d / "exported.txt").is_file():
            self.skipTest("needs device build output")
        exports = set((d / "exported.txt").read_text(encoding="utf8").split())
        aliases = dict(reversed(line.split()) for line in
                       (d / "aliases.txt").read_text(encoding="utf8").splitlines())
        old = "_$s8StoreKit14PurchaseIntentV11GPTCompat16E9g16_offerAA7ProductV17SubscriptionOfferVSgv"
        for suffix in ("g", "pMV"):
            self.assertIn(old + suffix, exports)
        self.assertEqual(aliases["_$s8StoreKit14PurchaseIntentV5offerAA7ProductV17SubscriptionOfferVSgvg"],
                         "_$s11GPTCompat1616CCPurchaseIntentV5offer8StoreKit7ProductV17SubscriptionOfferVSgvg")

    def test_shared_build_preserves_328(self):
        d = profiles.ROOT / "build/iphoneos"
        if not (d / "exported.txt").is_file():
            self.skipTest("needs device build output")
        targets = set()
        for path in (profiles.ROOT / "apps/chatgpt328/data").glob("report_*.txt"):
            targets.update(re.findall(r"^[FA]\t(\S+)$", path.read_text(encoding="utf8"), re.M))
        self.assertEqual(len(targets), 844)
        self.assertFalse(targets - set((d / "exported.txt").read_text(encoding="utf8").split()))
        traps = re.findall(r'^\s*\.globl\s+"([^"]+)"', (d / "stubs.s").read_text(encoding="utf8"), re.M)
        self.assertFalse(targets.intersection(traps))
