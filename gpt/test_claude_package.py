"""Offline Claude staging checks. No bundle or Apple SDK required."""
import plistlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tools import app_profile, compat_plist, os16_floor
from gpt import verify_claude


class ClaudePackageTests(unittest.TestCase):
    def test_omit_validation(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(app_profile, "ROOT", Path(tmp)):
            path = Path(tmp) / "apps/demo/app.env"
            path.parent.mkdir(parents=True)
            base = ('APP_ID=demo\nBUNDLE=Demo.app\nEXE=Demo\nBUNDLE_ID=org.demo\n'
                    'ASSET_TAG=demo\nBINARIES="MAIN=Demo LIB=Frameworks/Lib.framework/Lib"\n')
            for bad in ('../X.framework', 'lib.framework', '*.framework', 'Lib.framework/Lib'):
                with self.subTest(bad=bad), self.assertRaises(ValueError):
                    path.write_text(base + f'OMIT_FRAMEWORKS={bad}\n', encoding="utf8")
                    app_profile.profile('demo')

    def test_original_traps_have_individual_reviews(self):
        rows, _ = verify_claude.profile()
        self.assertEqual(len(verify_claude.audited_stubs(rows)), 90)

    def test_floor_omits_only_excluded_frameworks(self):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = Path(tmp, "Demo.app")
            fw = bundle / "Frameworks"
            (fw / "Empty.framework").mkdir(parents=True)
            # No Info.plist inside the excluded shell. No nested image in
            # that shell should be scanned, even when it has a dylib suffix.
            (fw / "Empty.framework/ignored.dylib").touch()
            (fw / "kept.dylib").touch()
            (bundle / "Info.plist").write_bytes(b"fixture")
            config = {"OMIT_FRAMEWORKS": "Empty.framework", "APP_DATA": "."}
            with patch.object(compat_plist, "app_version"), patch.object(app_profile, "binaries", return_value={}), \
                    patch.object(os16_floor, "compat_images", return_value={}), patch.object(os16_floor, "scan") as scan:
                images = os16_floor.inputs(config, bundle, None, tmp)
            scan.assert_called_once_with(fw / "kept.dylib")
            self.assertEqual(set(images), {"/App/Frameworks/kept.dylib"})

    def test_stage(self):
        config = app_profile.profile('claude')
        self.assertEqual(config['OMIT_FRAMEWORKS'], 'Sentry.framework')
        self.assertEqual(config['SIM_APP_GROUPS'], '1')
        self.assertEqual(config['SKIP_SWIFTUI_VIEWDEBUG'], '1')
        for build in (None, 'test 2000-01-01'):
            with self.subTest(build=build), tempfile.TemporaryDirectory() as tmp:
                main = Path(tmp) / "Info.plist"
                fw = Path(tmp) / "Frameworks/Lib.framework/Info.plist"
                strings = Path(tmp) / "test.lproj/InfoPlist.strings"
                nested = Path(tmp) / "Other.bundle/test.lproj/InfoPlist.strings"
                fw.parent.mkdir(parents=True)
                strings.parent.mkdir()
                nested.parent.mkdir(parents=True)
                main.write_bytes(plistlib.dumps(dict(MinimumOSVersion='18.0',
                    NSCalendarsFullAccessUsageDescription='Calendar',
                    NSRemindersFullAccessUsageDescription='Reminders')))
                fw.write_bytes(plistlib.dumps(dict(MinimumOSVersion='15.0')))
                strings.write_bytes(plistlib.dumps(dict(NSCalendarsFullAccessUsageDescription='Localized',
                    NSRemindersFullAccessUsageDescription='New', NSRemindersUsageDescription='Existing'),
                    fmt=plistlib.FMT_BINARY))
                nested.write_bytes(b'unrelated')
                compat_plist.stage([main, fw], config, build)
                data = plistlib.loads(main.read_bytes())
                self.assertEqual(data['MinimumOSVersion'], '16.0')
                self.assertEqual(data.get('GPTCompat16Build'), build)
                # The log can be taken from the Files app, also on a phone without a jailbreak.
                shared = True if build else None
                self.assertEqual(data.get('UIFileSharingEnabled'), shared)
                self.assertEqual(data.get('LSSupportsOpeningDocumentsInPlace'), shared)
                self.assertEqual(data['NSCalendarsUsageDescription'], 'Calendar')
                self.assertEqual(data['NSRemindersUsageDescription'], 'Reminders')
                self.assertEqual(plistlib.loads(fw.read_bytes()), dict(MinimumOSVersion='15.0'))
                self.assertTrue(strings.read_bytes().startswith(b'bplist'))
                locale = plistlib.loads(strings.read_bytes())
                self.assertEqual(locale['NSCalendarsUsageDescription'], 'Localized')
                self.assertEqual(locale['NSRemindersUsageDescription'], 'Existing')
                self.assertEqual(nested.read_bytes(), b'unrelated')
