"""Offline checks for the two-level runtime comparison."""
import csv
import gzip
import io
import json
from pathlib import Path
import tempfile
import unittest

from tools import os16_device
from tools.os16_floor import APP, LIBS, Answer, Namespace, Need, check, compat_images, report, requirements


MAIN = APP + "Demo"


def image(name, exports=(), imports=(), loads=(), reexports=(), aliases=(), **more):
    return dict(id=name, exports=exports, imports=imports, reexports=reexports,
                loads=[(lib, "S") for lib in (*loads, *reexports)], aliases=aliases, **more)


class FloorTests(unittest.TestCase):
    def test_simulator_probe_matches_only_exact_runtime_and_libsystem(self):
        lib = os16_device.SYSTEM
        app = {MAIN: image("", imports=[("S", lib, "_found"), ("S", "/Other", "_found"),
                                        ("S", lib, "_wide"), ("S", lib, "_lost")])}
        needs = requirements(app)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp, "inventory.jsonl.gz")
            with gzip.open(root, "wt", encoding="utf8") as out:
                print(json.dumps(dict(format=1, runtime="16.2", build="fixture")), file=out)
                for row in [image(lib), image("/Other")]:
                    print(json.dumps(row), file=out)
            probe = Path(tmp, "libsystem.tsv")
            lines = ("libSystem.B\t16.2\tfixture\n"
                     "_found\t1\tlibsystem_kernel.dylib\t1\tlibsystem_kernel.dylib\n"
                     "_wide\t0\t-\t1\tlibsystem_kernel.dylib\n"
                     "_lost\t0\t-\t0\t-\n")
            probe.write_text(lines, encoding="utf8")
            with self.assertRaises(ValueError):
                os16_device.probes([probe])
            probe.write_text(lines.replace("fixture", "wrong") + "DONE\n", encoding="utf8")
            _, wrong = check(root, MAIN, app, needs, os16_device.probes([probe]))
            self.assertFalse(any(r.provider for r in wrong.values()))
            probe.write_text(lines + "DONE\n", encoding="utf8")
            _, results = check(root, MAIN, app, needs, os16_device.probes([probe]))
            self.assertEqual([n for n, r in results.items() if r.provider], [Need(MAIN, "S", lib, "_found")])
            out = io.StringIO()
            counts = report(out, results, results)
            self.assertEqual(counts["unanswered"], 3)
            self.assertEqual(counts["probed_S"], 1)
            self.assertIn("probe_both", out.getvalue())
            self.assertIn("RTLD_FIRST", out.getvalue())

    def test_ordinary_probe_requires_complete_runtime_reexport_chain(self):
        root = os16_device.SYSTEM
        sim = "/usr/lib/system/libsystem_sim_platform.dylib"
        host = "/usr/lib/system/libsystem_sim_platform_host.dylib"
        terminal = "/usr/lib/system/libsystem_platform.dylib"
        images = {root: image(root, reexports=[sim]), sim: image(sim, reexports=[host]),
                  host: image(host, loads=[terminal])}
        row = ("", "libsystem_platform.dylib")
        self.assertIsNone(os16_device.probe_match(row, os16_device.host_reexports(images)))
        images[host] = image(host, reexports=[terminal])
        known = os16_device.host_reexports(images)
        self.assertTrue(os16_device.probe_match(row, known))
        self.assertIsNone(os16_device.probe_match(("", "libother.dylib"), known))

    def test_tbd_filters_targets_reexports_and_unrelated_documents(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, "libSystem.B.tbd")
            path.write_text("""--- !tapi-tbd
install-name: '/usr/lib/libSystem.B.dylib'
reexported-libraries:
  - targets: [ arm64-ios ]
    libraries: [ '/lib' ]
  - targets: [ arm64e-ios ]
    libraries: [ '/unreachable' ]
--- !tapi-tbd
install-name: '/lib'
exports:
  - targets: [ armv7-ios, arm64-ios ]
    symbols: [ _foo ]
  - targets: [ armv7-ios ]
    symbols: [ _not_arm64 ]
reexports:
  - targets: [ arm64-ios ]
    symbols: [ _alias ]
--- !tapi-tbd
install-name: '/unreachable'
exports:
  - targets: [ arm64-ios ]
    symbols: [ _other ]
""", encoding="utf8")
            self.assertEqual(os16_device.device_exports(path), {"_foo": "/lib", "_alias": "/lib"})

    def test_compressed_inputs(self):
        main = image("", imports=[("S", "/System", "_required")], loads=["/System"])
        libs = [image("@rpath/" + lib) for lib in LIBS]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, "inventory.jsonl.gz")

            def write(header, rows):
                with gzip.open(path, "wt", encoding="utf8") as f:
                    for row in [dict(format=1, **header), *rows]:
                        print(json.dumps(row), file=f)

            write(dict(platform="iphonesimulator"), libs)
            with self.assertRaises(ValueError):
                compat_images(path)
            write(dict(platform="iphoneos"), libs[:-1])
            with self.assertRaises(ValueError):
                compat_images(path)
            write(dict(platform="iphoneos"), libs)
            app = {MAIN: main, **compat_images(path)}
            self.assertEqual(len(app), 4)
            write(dict(runtime="16.2", build="fixture"), [image("/System", ["_required"])])
            _, result = check(path, MAIN, app, requirements(app))
            self.assertEqual(result[Need(MAIN, "S", "/System", "_required")], Answer("/System"))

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

    def test_original_strong_import_cannot_silently_become_null(self):
        lib = "@rpath/" + LIBS[0]
        needs = [Need(MAIN, "W", lib, sym) for sym in (
            "_$s7FailureSciTl", "_$sScfsE13checkIsolatedyyF", "_added", "_already_weak")]
        missing = {need: Answer("") for need in needs}
        counts = report(io.StringIO(), missing, missing, set(needs[:3]))
        self.assertEqual(counts["unanswered"], 1)
        self.assertEqual(counts["unexpected_null"], 1)
        self.assertEqual(counts["reserved_descriptor"], 1)
        self.assertEqual(counts["reserved_default"], 1)
        self.assertEqual(counts["compat_weak_null"], 1)


if __name__ == "__main__":
    unittest.main()
