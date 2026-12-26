"""Synthetic Swift layouts for the audited Claude generic adaptations."""
import unittest
from unittest.mock import patch

from gpt.test_claude_decoder import Sparse
from tools import claude_packs as packs
from tools import claude_intents as intents


class CardVisibility(unittest.TestCase):
    def test_both_sites_and_abi_fail_closed(self):
        data = Sparse()
        for at, value in intents.ORIGINAL.items():
            data.word(at, value)
        with patch.object(intents, "struct", data):
            for at, value in intents.ORIGINAL.items():
                data.word(at, value ^ 1)
                before = dict(data)
                with self.assertRaises(ValueError):
                    intents.hide_ask_buttons(data, [])
                self.assertEqual(before, data)
                data.word(at, value)
            intents.hide_ask_buttons(data, [])
            def read(at):
                return data.unpack_from("<I", data, at)[0]
            self.assertEqual(0x1b20258 + 4 * (read(0x1b20258) & 0x3ffffff), 0x1b2030c)
            self.assertEqual(read(0x1b20254), 0x52800038)
            self.assertEqual(read(0x1a0d5c4), 0x52800035)
            self.assertEqual(read(0x1a0d5d8), 0x52800035)
            for at, value in intents.ORIGINAL.items():
                if at not in intents.HIDDEN:
                    self.assertEqual(read(at), value)



def witness(count):
    data = Sparse()
    data.pack_into("<III", data, 4, 0x4233dfc - 4, 0, 0x01030100)
    data.pack_into("<6I", data, 16, 0xa0, 0x3e11b20 - 20, 9, 1, 0, count)
    end = 40 + 8 * count
    for i in range(40, end, 8):
        # Both indirect and direct references, including a backwards one.
        data.word(i, 0x101 + i)
        data.word(i+4, 3 - i)
    data.pack_into("<III", data, end, 0x30000, 0, 0)
    data.word(end+12, 0x1234)
    return data


QUERY = 0x425f138
OVERRIDES = (0x425fa40, 0x425fab8, 0x15a788, 0x425fa40, 0x425fac0, 0xd4af0)


def query():
    data = Sparse()
    for location, target in ((QUERY + 12, 0x18574), (QUERY + 20, 0x3e4f09c),
                             (QUERY + 48, 0x399c1b8), (QUERY + 72, 0x4930fb1),
                             (0x399c1bc, 0x545524), (0x3e4f09d, 0x425fa40)):
        data.word(location, target-location)
    data.word(QUERY, 0x400000d0)
    data.pack_into("<5I", data, QUERY+24, 3, 27, 3, 0, 27)
    data.pack_into("<4HB", data, QUERY+52, 1, 1, 3, 1, 0x81)
    data.word(QUERY+64, 0xa0)
    data.pack_into("<6I", data, QUERY+76, 0x10002, 0x10000, 0, 0x20001, 0, 2)
    for i, target in enumerate(OVERRIDES):
        at = QUERY + 100 + i * 4
        data.word(at, target-at)
    data.word(QUERY+124, 0x1234)
    data.word(0x425fa5c, 24)
    data[0x3e4f0b4:0x3e4f0bd] = b"QzxQp_tG\0"
    data.word(0x54553c, 0x91000000 | (216 << 10) | 4)  # ADD x4, x0, #216
    for at, base, dst in ((0xd4b20, 12, 23), (0xd4c94, 8, 8)):
        data.word(at, 0xf9400000 | (24 << 10) | (base << 5) | dst)
    return data


@patch.object(packs, "struct", Sparse)
class PackTests(unittest.TestCase):
    def test_resilient_witness_targets_and_private_argument_survive(self):
        for count in (1, 4):
            data = witness(count)
            before = Sparse(data)
            packs.lower_conditional(data, 0, count)
            self.assertEqual(packs.word(data, 12), 0x30100)
            self.assertEqual(packs.word(data, 16), 0x80)
            self.assertEqual(packs.word(data, 28), count)
            end = 32 + count * 8
            for at in range(32, end, 4):
                self.assertEqual(data.relative(at), before.relative(at+8))
            self.assertEqual(data[end:end+12], before[end+8:end+20])
            self.assertEqual(data[end+12:end+20], bytes(8))
            self.assertEqual(packs.word(data, end+20), 0x1234)

    def test_query_class_layout_and_overrides(self):
        d = QUERY
        data = query()
        packs.lower_query(data, d, [])
        self.assertEqual(data.unpack_from("<5I", data, d+24), (3, 28, 4, 0, 28))
        self.assertEqual(data.unpack_from("<4HB", data, d+52), (1, 0, 4, 0, 128))
        self.assertEqual(packs.word(data, d+64), 2)
        self.assertEqual(tuple(data.relative(at) for at in range(d+68, d+92, 4)), OVERRIDES)
        self.assertEqual(data.relative(d+20), d+92)
        self.assertEqual(data.relative(d+93), OVERRIDES[0])
        self.assertEqual(data[d+97:d+101], b"yxG\0")
        self.assertEqual(packs.word(data, d+124), 0x1234)
        self.assertEqual(packs.word(data, 0x54553c) >> 10 & 4095, 224)
        for at in (0xd4b20, 0xd4c94):
            self.assertEqual(packs.word(data, at) >> 10 & 4095, 27)

    def test_changed_shapes_rejected(self):
        for at in (12, 16, 24, 28, 36, 40, 72):
            with self.subTest(witness=at):
                data = witness(4)
                data.word(at, 0)
                with self.assertRaises(ValueError):
                    packs.lower_conditional(data, 0, 4)
        for at in (QUERY+28, QUERY+56, QUERY+76, QUERY+96, QUERY+100,
                   0x425fa5c, 0x3e4f09d, 0x54553c, 0xd4b20, 0xd4c94):
            with self.subTest(query=at):
                data = query()
                data.word(at, 0)
                with self.assertRaises(ValueError):
                    packs.lower_query(data, QUERY, [])

    def test_empty_conformance_has_a_separate_type_but_reuses_the_template(self):
        b, src = Sparse(), 0x39b4760
        b.pack_into("<iii4I", b, src, 0x42ffdd8-src, 0x425eed8-src-4, 0x4c98620-src-8,
                    0x20000, 0x10019, 0, 0)
        before = Sparse(b)
        packs.isolate_conformance(b)
        self.assertEqual(b.relative(0x7520), 0x7500)
        self.assertEqual(b.relative(0x7504), 0x7300)
        for j in (0, 8):
            self.assertEqual(b.relative(0x7500+j), before.relative(src+j))
        self.assertEqual(b[0x750c:0x751c], before[src+12:src+28])
        self.assertEqual(b[src:src+28], before[src:src+28])
        for at in (0x7520, src, src+4, src+8, src+12, src+16, src+24):
            bad = Sparse(before)
            bad.word(at, 1)
            with self.assertRaises(ValueError):
                packs.isolate_conformance(bad)

    def test_isolated_descriptor_rebases_all_references(self):
        d, out = 0x425ef50, 0x7380
        b = Sparse()
        b.word(d, 0xd1)
        b.word(d+24, 7)
        b.word(d+36, 0x30001)
        b.word(d+40, 5)
        b.word(d+4, 0x425eed8-d-4)
        refs = (8, 12, 16, 32, 52, 56, 64, 68, 76, 80)
        for j in refs:
            b.word(d+j, 0x1001-j if j & 4 else -0x1804)
        for j in (48, 60, 72):
            b.word(d+j, 0x80)
        pattern = b.relative(d+32)
        before = Sparse(b)
        packs.isolate_empty(b, d, out, 3, pattern)
        self.assertEqual(b.relative(out+4), 0x7300)
        for j in refs:
            self.assertEqual(b.relative(out+j), before.relative(d+j))
        self.assertEqual(b[out+36:out+52], before[d+36:d+52])
        self.assertEqual(b[d:d+84], before[d:d+84])
        # Never write over load commands, prior data, or a changed cache.
        for at in (20, out+80, d+28, d+32, d+4, d+56):
            with self.subTest(bad=at):
                bad = Sparse(before)
                bad.word(at, {20: out, d+56: 0}.get(at, 1))
                with self.assertRaises(ValueError):
                    packs.isolate_empty(bad, d, out, 3, pattern)
