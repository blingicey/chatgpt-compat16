"""Preflight tests use in-memory records only, without any application images."""
from pathlib import Path
import unittest
from unittest.mock import patch

from tools import os16_floor as floor
from tools.verify_package import check_bindings


MAIN = floor.APP + "Demo"
GPT, OBS, SYNC = ("@rpath/" + lib for lib in floor.LIBS)


class PackageTests(unittest.TestCase):
    def setUp(self):
        self.libs = {lib: dict(id=lib, build_platform=2, loads=[], imports=[], aliases=[],
                               exports=[], reexports=[]) for lib in (GPT, OBS, SYNC)}
        self.libs[GPT].update(absolute={"__swiftImmortalRefCount": 0x80000004ffffffff},
                              exports=["_required", "_data"])
        self.app = dict(id="", rpaths=["@executable_path/Frameworks"], reexports=[], exports=[], aliases=[],
                        loads=[(lib, "S") for lib in self.libs],
                        imports=[("S", GPT, "_required"), ("W", GPT, "_data"), ("W", GPT, "_optional")],
                        downgraded={(GPT, "_data")})
        self.images = {MAIN: self.app, **{floor.APP + "Frameworks/" + lib[7:]: record
                                         for lib, record in self.libs.items()}}

    def test_weak_data_and_reserved(self):
        self.app["imports"].append(("W", GPT, "_$s7FailureSciTl"))
        self.app["downgraded"].add((GPT, "_$s7FailureSciTl"))
        self.assertEqual(check_bindings(MAIN, self.images), 2)
        self.libs[GPT]["exports"].remove("_data")
        with self.assertRaisesRegex(ValueError, "_data"):
            check_bindings(MAIN, self.images)

    def test_activity_bridge_required_even_when_weak(self):
        self.libs[GPT]["imports"].append(("W", SYNC, "_cc16_activity_endTu"))
        with self.assertRaisesRegex(ValueError, "libswiftSynchronization.*_cc16_activity_endTu"):
            check_bindings(MAIN, self.images)
        self.libs[SYNC]["exports"].append("_cc16_activity_endTu")
        self.assertEqual(check_bindings(MAIN, self.images), 3)

    def test_wrong_provider(self):
        self.app["imports"].append(("S", OBS, "_required"))
        with self.assertRaisesRegex(ValueError, "libswiftObservation.*_required"):
            check_bindings(MAIN, self.images)

    def test_wrong_file(self):
        with patch.object(floor, "scan", side_effect=[self.libs[OBS], self.libs[GPT], self.libs[SYNC]]):
            with self.assertRaisesRegex(ValueError, "install name"):
                floor.compat_images(Path.cwd())

    def test_absent_rpath(self):
        self.app["rpaths"] = []
        with self.assertRaisesRegex(ValueError, "unresolved"):
            check_bindings(MAIN, self.images)

    def test_simulator(self):
        self.libs[SYNC]["build_platform"] = 7
        with self.assertRaisesRegex(ValueError, "device library"):
            check_bindings(MAIN, self.images)

    def test_not_absolute(self):
        self.libs[GPT]["exports"].append("__swiftImmortalRefCount")
        self.libs[GPT]["absolute"].clear()
        with self.assertRaisesRegex(ValueError, "absolute"):
            check_bindings(MAIN, self.images)
