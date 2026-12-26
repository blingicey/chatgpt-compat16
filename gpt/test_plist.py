import plistlib
import unittest

from tools.compat_plist import app_version, update


class PlistTest(unittest.TestCase):
    def test_profile(self):
        data = dict(CFBundleIdentifier="org.example.demo", CFBundleExecutable="Demo",
                    CFBundleShortVersionString="3.4.5")
        config = dict(APP_ID="demo", BUNDLE_ID="org.example.demo", EXE="Demo")
        self.assertEqual(app_version(plistlib.dumps(data), config), "3.4.5")
        with self.assertRaisesRegex(ValueError, "Invalid CFBundleShortVersionString"):
            app_version(plistlib.dumps(dict(data, CFBundleShortVersionString="../v1")), config)
        config["VERSION"] = "3.4.5"
        self.assertEqual(app_version(plistlib.dumps(data, fmt=plistlib.FMT_BINARY), config), "3.4.5")
        for key in data:
            with self.subTest(field=key), self.assertRaisesRegex(ValueError, key):
                app_version(plistlib.dumps(dict(data, **{key: "3.4.6"})), config)

    def test_staging(self):
        for fmt in (plistlib.FMT_BINARY, plistlib.FMT_XML):
            raw = plistlib.dumps(dict(MinimumOSVersion="18.0", Other=["a"]), fmt=fmt)
            framework = update(raw)
            app = update(raw, "sample 2000-01-01")
            self.assertEqual(app[:6], raw[:6])
            self.assertEqual(framework[:6], raw[:6])
            self.assertEqual(plistlib.loads(framework), dict(MinimumOSVersion="16.0", Other=["a"]))
            self.assertEqual(plistlib.loads(app), dict(MinimumOSVersion="16.0", Other=["a"],
                UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True, GPTCompat16Build="sample 2000-01-01",
                GPTCompat16ObsDyn=True, GPTCompat16ObsUnmask=True, GPTCompat16ObsPump=True))
            choices = dict(GPTCompat16ObsDyn=0, GPTCompat16ObsPump=False, GPTCompat16ObsUnmask=False)
            edited = plistlib.loads(update(plistlib.dumps(choices, fmt=fmt), "test"))
            for k, v in choices.items():
                self.assertEqual(edited[k], v)
            old = plistlib.dumps(dict(MinimumOSVersion="14.5"), fmt=fmt)
            self.assertEqual(plistlib.loads(update(old))["MinimumOSVersion"], "14.5")
