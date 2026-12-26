import gzip
from pathlib import Path
import tempfile
import unittest

from tools.os16_objc import Inventory, References, changes, live_rules, read


class ObjCFloorTests(unittest.TestCase):
    def test_inherited_method_and_namespace(self):
        refs = References(classes={"UIView"})
        base = Inventory(parents={"UIView": "NSObject", "NSObject": ""},
                         methods={"UIView": {("-", "shared"): "@@:", ("+", "shared"): "@@:"}})
        floor = Inventory(parents=base.parents, methods={"NSObject": {("-", "shared"): "@@:"}})
        self.assertEqual(list(changes(refs, base, floor)),
                         [("method-candidate", "UIView", "+", "shared", "@@:", None)])

    def test_metadata_differences(self):
        refs = References(classes={"NewClass", "Unloaded"}, protocols={"NewProtocol"})
        base = Inventory(parents={"NewClass": ""}, protocols={"NewProtocol"},
                         symbols={"AGGraphGetValue": 1}, layout={"ForEach.id": "direct"})
        floor = Inventory(symbols={"AGGraphGetValue": 0}, layout={"ForEach.id": "keyPath"})
        self.assertEqual(list(changes(refs, base, floor)), [
            ("class", "NewClass"), ("class-unseen-both", "Unloaded"), ("protocol", "NewProtocol"),
            ("dlsym", "AGGraphGetValue", 1, 0), ("layout", "ForEach.id", "direct", "keyPath")
        ])
        with self.assertRaisesRegex(ValueError, "different probes"):
            list(changes(refs, base, Inventory()))

    def test_completeness_and_filter(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "objc.tsv.gz"
            text = ("V\t16.4\nC\tNSObject\t\nC\tUIScrollView\tNSObject\nP\tNSObject\n"
                    "D\tAGGraphGetValue\t1\nL\tForEach.id\tkeyPath\n"
                    "M\tUIScrollView\t-\tsample\tq@:\nM\tUIScrollView\t-\tskip\tq@:\n")
            path.write_bytes(gzip.compress(text.encode()))
            with self.assertRaisesRegex(ValueError, "missing DONE"):
                read(path, {"sample"})
            path.write_bytes(gzip.compress((text + "DONE\n").encode()))
            inv = read(path, {"sample"})
            self.assertEqual(inv.inherited("UIScrollView"), {("-", "sample"): "q@:"})

    def test_dynamic_body_selected_offset(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "stderr.txt"
            path.write_text("[GPTCompat16][obs] rule SwiftUI.DynamicBody<T> fields=["
                            "_container@0:AttributeGraph.Attribute<T>, _state@4:Swift.Int] -> 0\n"
                            "[GPTCompat16][obs] rule SwiftUI.StaticBody<T> (not forced)\n")
            self.assertEqual(live_rules(path), [("SwiftUI.DynamicBody", "_container@0", "0")])


if __name__ == "__main__":
    unittest.main()
