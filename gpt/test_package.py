"""Preflight tests use in-memory records only, without any application images."""
from pathlib import Path
import unittest
from unittest.mock import patch

from tools import os16_floor as floor
from tools.verify_package import CGF, URL_GETTERS, check_bindings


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

    def test_system_framework_not_hidden_by_the_package(self):
        self.app["searched"] = ["Charts.framework/Charts"]
        check_bindings(MAIN, self.images)
        self.images[floor.APP + "Frameworks/Charts.framework/Charts"] = dict(self.libs[OBS], id="@rpath/Charts.framework/Charts")
        with self.assertRaisesRegex(ValueError, "Charts"):
            check_bindings(MAIN, self.images)

    def test_keychain_calls_all_go_one_way(self):
        security = "/System/Library/Frameworks/Security.framework/Security"
        self.app["imports"].append(("S", security, "_SecItemAdd"))
        check_bindings(MAIN, self.images)
        self.app["imports"].append(("S", GPT, "_cc16_kcUpdate"))
        self.libs[GPT]["exports"].append("_cc16_kcUpdate")
        with self.assertRaisesRegex(ValueError, "bypass.*_SecItemAdd"):
            check_bindings(MAIN, self.images)

    def test_keychain_calls_keep_their_meaning(self):
        self.libs[GPT]["exports"].extend(["_cc16_kcUpdate", "_cc16_kcDelete"])
        self.app["imports"].append(("S", GPT, "_cc16_kcDelete"))
        self.app["renamed"] = [("_SecItemDelete", "S", GPT, "_cc16_kcDelete")]
        check_bindings(MAIN, self.images)
        for wrong in (("_SecItemUpdate", "S", GPT, "_cc16_kcDelete"), ("_SecItemDelete", "W", GPT, "_cc16_kcDelete"),
                      ("_SecItemDelete", "S", OBS, "_cc16_kcDelete"), ("_other", "S", GPT, "_cc16_kcDelete")):
            with self.subTest(renamed=wrong):
                self.app["renamed"] = [wrong]
                with self.assertRaisesRegex(ValueError, "became"):
                    check_bindings(MAIN, self.images)

    def test_wrong_provider(self):
        self.app["imports"].append(("S", OBS, "_required"))
        with self.assertRaisesRegex(ValueError, "libswiftObservation.*_required"):
            check_bindings(MAIN, self.images)

    def test_url_getters(self):
        self.assertEqual(len(URL_GETTERS), 6)
        self.libs[GPT]["exports"].extend(URL_GETTERS)
        imports = [("S", GPT, symbol) for symbol in sorted(URL_GETTERS)]
        self.images[CGF] = dict(self.app, imports=imports)
        self.assertEqual(check_bindings(MAIN, self.images), 8)
        for i, original in enumerate(imports):
            with self.subTest(symbol=original[2]):
                imports[i] = ("S", "/System/Library/Frameworks/Foundation.framework/Foundation", original[2])
                with self.assertRaisesRegex(ValueError, "must bind strongly"):
                    check_bindings(MAIN, self.images)
                imports[i] = original
        imports.pop()
        with self.assertRaisesRegex(ValueError, "missing URL getter"):
            check_bindings(MAIN, self.images)

    def test_url_getter_checks_all_images_and_actual_provider(self):
        query = "_$s10Foundation3URLV5query14percentEncodedSSSgSb_tF"
        self.libs[GPT]["exports"].append(query)
        self.app["imports"].append(("W", GPT, query))
        with self.assertRaisesRegex(ValueError, "must bind strongly"):
            check_bindings(MAIN, self.images)
        self.app["imports"][-1] = ("S", GPT, query)
        self.assertEqual(check_bindings(MAIN, self.images), 3)
        self.libs[GPT]["exports"].remove(query)
        self.libs[GPT]["aliases"].append((query, OBS, query))
        self.libs[OBS]["exports"].append(query)
        with self.assertRaisesRegex(ValueError, "must bind strongly"):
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
