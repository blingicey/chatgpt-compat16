import re
import struct
import unittest

from tools import flatten_symbols as F

SVG = ('<?xml version="1.0"?>\n<svg version="1.1" viewBox="0 0 10 20"><g id="s" transform="matrix(0.5 0 0 0.5 -1 -2)">'
       '<path d="{}"/></g></svg>\n')


def catalog(content, packed=1):
    """An asset file with one drawing, as far as the tool reads it."""
    block = bytearray(184 + 8)
    block[0:4], block[24:28], block[40:48] = b'ISTC', b' GVS', b'name.svg'
    struct.pack_into('<I', block, 168, 8)
    struct.pack_into('<I', block, 180, len(content) + 12)
    block += struct.pack('<4sII', b'DWAR', packed, len(content)) + content
    table = struct.pack('>IIIII', 2, 0, 0, 64, len(block))
    return b'BOMStore' + struct.pack('>IIII', 1, 2, 32, 20) + bytes(8) + table + bytes(12) + bytes(block)


def drawing(data):
    start, length = struct.unpack_from('>II', data, 32 + 12)
    block = data[start:start+length]
    size, = struct.unpack_from('<I', block, 180)
    assert 192 + size == length
    return F.decode(block[192+12:])


class FlattenTests(unittest.TestCase):
    def path(self, d):
        return re.search(r' d="([^"]*)"', F.flatten(SVG.format(d).encode()).decode())[1]

    def test_paths(self):
        # y moves by -2 and 0.09 * 20 of the canvas.
        self.assertEqual(self.path('M2 4L4 8H6V10Z'), 'M0 1.8L1 3.8H2V4.8Z')
        self.assertEqual(self.path('m2 4 2 4-2-4'), 'M0 1.8l1 2l-1 -2')
        self.assertEqual(self.path('M2 4q-8.5.5-1.5-5t1 1'), 'M0 1.8q-4.25 0.25 -0.75 -2.5t0.5 0.5')
        self.assertEqual(self.path('M2 4a2 2 0 012 4A2 2 0 1 0 4 8'), 'M0 1.8a1 1 0 0 1 1 2A1 1 0 1 0 1 3.8')
        for bad in ('M2 4X1', '3 4', 'M2 4Z5 5', 'M2'):
            with self.assertRaises((ValueError, IndexError)):
                self.path(bad)

    def test_own_transform(self):
        text = SVG.replace('<path ', '<path class="a" transform="matrix(2 0 0 4 10 20)" ').format('M2 4')
        self.assertIn(b'<path class="a" d="M6 17.8"/>', F.flatten(text.encode()))

    def test_no_transform(self):
        self.assertIsNone(F.flatten(SVG.replace(' transform="matrix(0.5 0 0 0.5 -1 -2)"', '').encode()))
        with self.assertRaises(ValueError):
            F.flatten(SVG.replace('0.5 0 0 0.5', '0.5 1 0 0.5').encode())

    def test_file(self):
        text = SVG.format('M2 4L4 8').encode()
        data = catalog(b'bvx-' + struct.pack('<I', len(text)) + text + b'bvx$')
        new, names, unread = F.patch(data)
        self.assertEqual((names, unread), (['name.svg'], []))
        self.assertEqual(drawing(new), F.flatten(text))
        self.assertEqual(new[:32], data[:32])
        self.assertEqual(new[64:len(data)], data[64:])
        self.assertEqual(F.patch(new), (new, [], []))

    def test_lzvn(self):
        # Three characters, six from three back, another character, five from three back (two codes), the end.
        packed = b'\xe3abc' + bytes([0x18, 3]) + b'\x46x' + b'\xf2\x06' + bytes(7)
        data = b'bvxn' + struct.pack('<II', 15, len(packed)) + packed + b'bvx$'
        self.assertEqual(F.decode(data), b'abcabcabcxbcxbc')


if __name__ == '__main__':
    unittest.main()
