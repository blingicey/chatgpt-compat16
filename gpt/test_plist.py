import plistlib
import unittest

from tools.compat_plist import update


class PlistTest(unittest.TestCase):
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
