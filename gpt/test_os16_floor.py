"""Offline checks for the two-level runtime comparison."""
import csv
import io
import unittest

from tools.os16_floor import APP, LIBS, Answer, Namespace, Need, report, requirements


MAIN = APP + "Demo"


def image(name, exports=(), imports=(), loads=(), reexports=(), aliases=(), **more):
    return dict(id=name, exports=exports, imports=imports, reexports=reexports,
                loads=[(lib, "S") for lib in (*loads, *reexports)], aliases=aliases, **more)


class FloorTests(unittest.TestCase):
    def test_two_level(self):
        app = {MAIN: image("", loads=["/Facade"], imports=[
            ("S", "/Facade", "_one"), ("S", "/Facade", "_two"),
            ("S", "/Facade", "_elsewhere"), ("W", "/Facade", "_never")])}
        system = [
            image("/Facade", reexports=["/A", "/B"], loads=["/Other"]),
            image("/A", reexports=["/Facade"]),
            image("/B", reexports=["/C"], aliases=[("_two", "/D", "_original")]),
            image("/C", reexports=["/D"]), image("/D", ["_one", "_original"]),
            image("/Other", ["_elsewhere"])]
        result = Namespace(MAIN, app, system).answers(requirements(app))
        self.assertEqual({n.symbol: a for n, a in result.items()}, {
            "": Answer("/Facade"), "_one": Answer("/D"), "_two": Answer("/D"),
            "_elsewhere": Answer("", "/Other"), "_never": Answer("")})

    def test_trie_forwarders_are_not_blanket_reexports(self):
        namespace = Namespace(MAIN, {MAIN: image("")}, [
            image("/A", aliases=[("_select", "/B", ""), ("_lost", "/C", "_old"),
                                 ("_loop", "/B", "_cycle")]),
            image("/B", ["_select", "_hidden"], aliases=[("_cycle", "/A", "_loop")])])
        self.assertEqual(namespace.provider("/A", "_select"), "/B")
        for symbol in ("_lost", "_hidden", "_loop"):
            self.assertFalse(namespace.provider("/A", symbol))

    def test_rpath_chain(self):
        dylib = APP + "Frameworks/Plugin"
        app = {
            MAIN: image("", loads=["@rpath/Plugin"], rpaths=["/usr/lib/swift", "@executable_path/Frameworks"]),
            dylib: image("@rpath/Plugin", rpaths=["@loader_path/Sub"]),
            APP + "Frameworks/Sub/Local": image("@rpath/Local"),
            APP + "Frameworks/Shared": image("@rpath/Shared")}
        system = [image("/usr/lib/swift/Shared", paths=["/usr/lib/Alternative"])]
        ns = Namespace(MAIN, app, system)
        self.assertEqual(ns.target(dylib, "@rpath/Shared"), "/usr/lib/swift/Shared")
        self.assertEqual(ns.target(dylib, "/usr/lib/Alternative"), "/usr/lib/swift/Shared")
        self.assertEqual(ns.target(dylib, "@rpath/Local"), APP + "Frameworks/Sub/Local")
        self.assertEqual(ns.target(dylib, "@loader_path/Shared"), APP + "Frameworks/Shared")
        self.assertIsNone(ns.target(dylib, "@rpath/Missing"))

    def test_special_ordinals(self):
        app = {MAIN: image("", ["_main"], loads=["/A"])}
        ns = Namespace(MAIN, app, [image("/A", ["_self"], loads=["/B"]),
                                   image("/B", ["_loaded"]), image("/C", ["_absent"])])
        self.assertEqual(ns.bind(Need("/A", "S", "0", "_self")), "/A")
        self.assertEqual(ns.bind(Need("/A", "S", "-1", "_main")), MAIN)
        for ordinal in ("-2", "-3"):
            self.assertEqual(ns.bind(Need(MAIN, "S", ordinal, "_loaded")), "/B")
            self.assertFalse(ns.bind(Need(MAIN, "S", ordinal, "_absent")))

    def test_missing_loads_and_weak_nulls(self):
        compat = "@rpath/" + LIBS[0]
        app = {MAIN: image("", loads=["/New", "/MissingBoth", "/Changed", compat],
                           imports=[("W", compat, "_null"), ("S", "/New", "_strong"),
                                    ("S", "/New", "_strong"), ("W", "/New", "_weak"),
                                    ("S", "/Changed", "_ok")],
                           rpaths=["@executable_path/Frameworks"]),
               APP + "Frameworks/" + LIBS[0]: image(compat)}
        needs = requirements(app)
        old = Namespace(MAIN, app, [image("/New", ["_strong", "_weak"]),
                                   image("/Changed", ["_ok"])]).answers(needs)
        new = Namespace(MAIN, app, [image("/Other", ["_strong", "_ok"]),
                                   image("/Changed", reexports=["/Other"])]).answers(needs)
        sink = io.StringIO()
        counts = report(sink, old, new)
        self.assertEqual(counts["missing_loads"], 2)
        self.assertEqual(counts["unanswered"], 1)
        self.assertEqual(counts["lost_strong"], 2)
        self.assertEqual(counts["lost_weak"], 1)
        self.assertEqual(counts["compat_weak_null"], 1)
        self.assertEqual(counts["baseline_missing_loads"], 1)
        rows = {r["symbol"]: r for r in csv.DictReader(io.StringIO(sink.getvalue()), delimiter="\t")}
        self.assertEqual(rows["_strong"]["resolution"], "relocated")
        self.assertEqual(rows["_strong"]["other_floor_exports"], "/Other")
        self.assertEqual(rows["_ok"]["change"], "provider_changed")
        self.assertEqual(rows["_weak"]["change"], "lost")
        self.assertEqual(rows["_null"]["change"], "missing_both")


if __name__ == "__main__":
    unittest.main()
