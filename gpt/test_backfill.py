"""Offline regression tests. No Apple tools or app binaries required.
Run from the worktree root with python -m unittest gpt.test_backfill
"""
from collections import Counter
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import re
import sys
import unittest
from unittest.mock import patch
from types import SimpleNamespace

from .check_exports import inventory, plan, scope, check

ROOT = Path(__file__).resolve().parents[1]
BORDER_IMPORT = '_$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc'
BORDER_SOURCE = '_$s7SwiftUI17ButtonBorderShapeVAA0E015GPTCompat16ConfMc'


class InventoryTests(unittest.TestCase):
    def test_routes_and_counts(self):
        rows = inventory()
        self.assertEqual(Counter((scope(r), r['target']) for r in rows),
                         {('local', 'F'): 142, ('local', 'A'): 2, ('local', 'D'): 80,
                          ('weak', 'D'): 201, ('null-requirement', 'D'): 34,
                          ('null-bridge', 'D'): 3, ('objc', 'D'): 10})
        self.assertEqual(Counter(r['plan'] for r in rows if r['framework'] == '_MapKit_SwiftUI'),
                         {'G_MapPosition': 9, 'G_MapCamera': 21, 'G_MapContent': 15, 'G_MapView': 3})
        for row in rows:
            with self.subTest(symbol=row['symbol']):
                self.assertEqual(plan(row), row['plan'])
                if scope(row) == 'local':
                    self.assertTrue(list((ROOT / 'shim').glob(row['plan'] + '.*')))
                pieces = [part.split(':') for part in row['by_image_S_W_bind_branch_load'].split(';')]
                self.assertEqual(row['strength'], 'STRONG' if any(p[1] == 'S' for p in pieces) else 'WEAK')
                self.assertTrue(set(row['reports'].split(',')) <= {p[0] for p in pieces})
                self.assertGreater(int(row['bindings']), 0)
                for i, field in enumerate(('bindings', 'stub_branches', 'got_loads')):
                    self.assertEqual(int(row[field]), sum(int(p[2].split('/')[i]) for p in pieces))

    def test_direct_exports(self):
        targets = {r['symbol']: r['plan'] for r in inventory()}
        # The two default implementations retain their s14 *source* names
        # explicitly. Check ownership against the actual SDK imports, and
        # verify both sides of the linker aliases when a build is present.
        layout = {
            '_$s7SwiftUI19UIViewRepresentableP11GPTCompat16E18g16__layoutOptionsyAA013_PlatformViewd6LayoutH0V0C4TypeQzFZ':
                '_$s7SwiftUI19UIViewRepresentablePAAE14_layoutOptionsyAA013_PlatformViewd6LayoutF0V0C4TypeQzFZ',
            '_$s7SwiftUI29UIViewControllerRepresentableP11GPTCompat16E18g16__layoutOptionsyAA013_PlatformViewe6LayoutI0V0cD4TypeQzFZ':
                '_$s7SwiftUI29UIViewControllerRepresentablePAAE14_layoutOptionsyAA013_PlatformViewe6LayoutG0V0cD4TypeQzFZ',
        }
        direct = set()
        for src in (ROOT / 'shim').glob('G_*'):
            text = src.read_text(encoding='utf8')
            # Exclude declarations that import existing iOS 16 symbols.
            for line in text.splitlines():
                if line.startswith('extern const') or '___cxa_throw' in line:
                    continue
                for s in re.findall(r'(?:@_silgen_name\("|__asm__\("|\.globl ")([^"]+)', line):
                    if s.startswith('g16_'):
                        continue
                    target = '_' + s if s.startswith('$s') else s
                    self.assertEqual(targets.get(layout.get(target, target)), src.stem, target)
                    self.assertNotIn(target, direct)
                    direct.add(target)
        # The Shape descriptor moved from a hand-written direct export to
        # the compiler-generated conformance in GPTCompat16Conf.
        self.assertNotIn(BORDER_IMPORT, direct)
        self.assertEqual(len(direct - layout.keys()), 16)
        self.assertTrue(layout.keys() <= direct)
        for path in (ROOT / 'build').glob('iphone*/aliases.txt'):
            pairs = [line.split() for line in path.read_text(encoding='utf8').splitlines()]
            for source, dest in layout.items():
                self.assertEqual([a for a, b in pairs if b == dest], [source])

    def test_traps_are_not_coverage(self):
        files = {'exported.txt': '_test\n_$s7FailureSciTl\n', 'missing_data.txt': '',
                 'stubs.s': '    .globl "_test"\n'}
        rows = [dict(symbol='_test', strength='STRONG', target='F', kind='function'),
                dict(symbol='_$s7FailureSciTl', strength='STRONG', target='D', kind='associated_type')]
        with patch.object(Path, 'read_text', lambda p, **kwargs: files[p.name]):
            result = [state for _, state, _ in check(Path('build'), rows)]
        self.assertEqual(result, ['trap', 'review-descriptor'])


class AliasTests(unittest.TestCase):
    def test_built_border_alias(self):
        # build.yml executes this suite after linking. In an offline source
        # checkout the synthetic test below exercises the same exact pair.
        builds = list((ROOT / 'build').glob('iphone*/aliases.txt'))
        if not builds:
            self.skipTest('no local linker alias list')
        for path in builds:
            with self.subTest(platform=path.parent.name):
                pairs = [line.split() for line in path.read_text(encoding='utf8').splitlines()]
                self.assertEqual([p for p in pairs if p and p[-1] == BORDER_IMPORT],
                                 [[BORDER_SOURCE, BORDER_IMPORT]])
                exports = set(path.with_name('exported.txt').read_text(encoding='utf8').split())
                self.assertTrue({BORDER_IMPORT, BORDER_SOURCE} <= exports)

    def test_append_only_pairing_and_wp(self):
        # Synthetic pass-0 names exercise the actual Python pairing script.
        # This is a logic test, not evidence of swiftc emitting the symbols.
        rows = inventory()
        examples = [
            ('_$ss8RangeSetVMa', 'type metadata accessor for GPTCompat16.CCRangeSet'),
            ('_$s15_MapKit_SwiftUI0A14CameraPositionVMa',
             'type metadata accessor for GPTCompat16.CCMKCameraPosition'),
            ('_$sSo10UITextItemC5UIKitE7ContentOMa', 'type metadata accessor for GPTCompat16.CCTextItemContent'),
            ('_$s6Charts10SectorMarkVAA12ChartContentAAWP',
             'protocol conformance descriptor for GPTCompat16.CCChartSector : Charts.ChartContent in GPTCompat16'),
            ('_$s8StoreKit7ProductV18SubscriptionPeriodV7monthlyAEvgZ',
             'static (extension in GPTCompat16):StoreKit.Product.SubscriptionPeriod.g16_monthly.getter : StoreKit.Product.SubscriptionPeriod'),
            ('_$s10AppIntents15AssistantIntentPAA0aD0Tb',
             'base conformance descriptor for GPTCompat16.CCAssistantIntent: AppIntents.AppIntent'),
            ('_$s10Foundation4DateV11FormatStyleV10AttributedVAadAMc',
             'protocol conformance descriptor for GPTCompat16.CCAttributedDateStyle : Foundation.FormatStyle in GPTCompat16'),
            ('_$s9HealthKit34HKElectrocardiogramQueryDescriptorV7ResultsV8IteratorVScIAAMc',
             'protocol conformance descriptor for GPTCompat16.CCECGDescriptor.Results.Iterator : Swift.AsyncIteratorProtocol in GPTCompat16'),
            ('_$ss28SingleValueEncodingContainerPsE6encodeyys6Int128VKF',
             '(extension in GPTCompat16):Swift.SingleValueEncodingContainer.g16_encode(Swift.Int128) throws -> ()'),
        ]
        targets = {s for s, _ in examples} | {BORDER_IMPORT}
        # Include a previously-matched SwiftUI alias and an existing WP.
        previous = {'_$sExistingMa': 'type metadata accessor for SwiftUI.Bindable',
                    '_$sExistingWP': 'protocol witness table for SwiftUI.Bindable : SwiftUI.View in SwiftUI'}
        names = {r['symbol']: r['demangled'] for r in rows if r['symbol'] in targets}
        self.assertEqual(set(names), targets)
        names.update(previous)
        exports = {f'_$sMock{i}Mc': d for i, (_, d) in enumerate(examples)}
        exports[BORDER_SOURCE] = ('protocol conformance descriptor for SwiftUI.ButtonBorderShape '
                                  ': SwiftUI.Shape in GPTCompat16Conf')
        exports.update({'_$sOldMa': 'type metadata accessor for GPTCompat16.CCBindable',
                        '_$sOldMc': 'protocol conformance descriptor for GPTCompat16.CCBindable : SwiftUI.View in GPTCompat16'})
        vfs = {'report': ''.join(f'D\t{s}\n' for s in names)}
        class File(StringIO):
            def __init__(self, name, mode):
                self.path = name
                self.save = mode != 'r'
                super().__init__('' if mode == 'w' else vfs[name])
                if mode == 'a':
                    self.seek(0, 2)
            def close(self):
                if self.save:
                    vfs[self.path] = self.getvalue()
                super().close()
        def run(cmd, **kwargs):
            if cmd[0] == 'nm':
                return SimpleNamespace(stdout='\n'.join(exports))
            self.assertEqual(cmd[:2], ['xcrun', 'swift-demangle'])
            return SimpleNamespace(stdout='\n'.join((names | exports)['_' + n]
                                                  for n in kwargs['input'].splitlines()))
        script = (ROOT / 'tools/aliases.py').read_text(encoding='utf8')
        with patch.object(sys, 'argv', ['aliases.py', 'pass0', 'aliases', 'defined', 'report']), \
             patch('subprocess.run', run), redirect_stdout(StringIO()):
            exec(compile(script, 'aliases.py', 'exec'), {'open': lambda n, m='r', **kw: File(n, m)})
        self.assertCountEqual(vfs['defined'].splitlines(), list(names))
        self.assertIn('_$sOldMa _$sExistingMa', vfs['aliases'])
        self.assertEqual(vfs['aliases'].splitlines().count(f'{BORDER_SOURCE} {BORDER_IMPORT}'), 1)
        self.assertNotIn(BORDER_IMPORT, vfs['wp.s'])
        self.assertEqual(len(vfs['aliases'].splitlines()), len(names) - 2)
        self.assertEqual(vfs['wp.s'].count('.space 512'), 2)
        self.assertEqual(vfs['wp.s'].count('    .quad 0\n    .quad 0\n'), 1)
        for wp in ('_$sExistingWP', examples[3][0]):
            self.assertIn(f'.quad "{wp}"', vfs['wp.s'].split('    .quad 0\n')[0])


if __name__ == '__main__':
    unittest.main()
