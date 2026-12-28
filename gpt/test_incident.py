"""tools/incident.py on synthetic exports: loader stop, exception, older log, no report, hang."""
import io
import json
from pathlib import Path
import tempfile
import unittest

from tools import incident

APP = "/private/var/containers/Bundle/Application/0000/ChatGPT.app/"
IMAGES = [
    dict(name="ChatGPT", path=APP + "ChatGPT", uuid="11111111-2222-3333-4444-555555555555", base=4295000000, size=100),
    dict(name="ChatGPT", path=APP + "Frameworks/ChatGPT.framework/ChatGPT", uuid="aaaaaaaa-0000-0000-0000-000000000001"),
    dict(name="libGPTCompat16.dylib", path=APP + "Frameworks/libGPTCompat16.dylib", uuid="bbbbbbbb-0000-0000-0000-000000000002"),
    dict(name="CoreFoundation", path="/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"),
]
LOG_OLD = ("08:00:00.100 +0.900 M launch build=dev app=1.2026.342 os=16.2.0 lib=aaa obs=aaa\n"
           "08:00:05.000 +5.800 M uncaught NSRangeException reason=old frames CGF+0x1\n")
LOG_NOW = ("09:30:00.250 +1.000 M launch build=dev app=1.2026.342 os=16.2.0 lib=bbb obs=bbb\n"
           "09:30:01.000 +1.750 M obs resolve base=1111\n"
           "09:30:02.000 +2.750 M fatal API: $s7SwiftUI4ViewPAAE6sample\n"
           "09:30:02.001 +2.751 M fatal frames CGF+0x2c9eb0 libGPTCompat16+0x10\n")


def ips(launch, capture, body):
    header = dict(app_name="ChatGPT", app_version="1.2026.342", build_version="1", os_version="iPhone OS 16.2 (20C65)")
    data = dict(procLaunch=launch, captureTime=capture, usedImages=IMAGES, **body)
    return json.dumps(header) + "\n" + json.dumps(data)


class IncidentTests(unittest.TestCase):
    def run_on(self, files):
        with tempfile.TemporaryDirectory() as tmp:
            paths = []
            for name, text in files.items():
                p = Path(tmp, name)
                p.write_text(text, encoding="utf8")
                paths.append(p)
            out = io.StringIO()
            incident.summarize(paths, out=out)
            return out.getvalue()

    def test_loader_stop_before_log(self):
        text = self.run_on({"ChatGPT-2026-12-26-091000.ips": ips(
            "2026-12-26 09:10:00.0000 +0900", "2026-12-26 09:10:00.5000 +0900",
            dict(termination=dict(namespace="DYLD", code=4, indicator="Symbol missing",
                                  details=["(terminated at launch; ignore backtrace)"],
                                  reasons=["Symbol not found: _$s11ActivityKit0A0C14ContentUpdatesVMn\n"
                                           "  Referenced from: " + APP + "Frameworks/ChatGPT.framework/ChatGPT"])))})
        self.assertIn("termination DYLD code=0x4", text)
        self.assertIn("Symbol not found: _$s11ActivityKit0A0C14ContentUpdatesVMn", text)
        self.assertIn("The loader stopped the process before libGPTCompat16 could write", text)
        self.assertNotIn("/var/containers", text)

    def test_exception_pairs_current_launch_not_older_log(self):
        body = dict(exception=dict(type="EXC_CRASH", signal="SIGABRT"),
                    termination=dict(namespace="SIGNAL", code=6),
                    threads=[dict(triggered=True, frames=[dict(imageIndex=2, imageOffset=0x10),
                                                          dict(imageIndex=1, imageOffset=0x2c9eb0)])],
                    lastExceptionBacktrace=[dict(imageIndex=3, imageOffset=0x99, symbol="__exceptionPreprocess",
                                                 symbolLocation=4), dict(imageIndex=0, imageOffset=0x500)])
        text = self.run_on({"GPTCompat16.prev.log": LOG_OLD, "GPTCompat16.log": LOG_NOW,
                            "ChatGPT-2026-12-26-093002.ips": ips("2026-12-26 09:30:00.1000 +0900",
                                                                 "2026-12-26 09:30:02.2000 +0900", body)})
        self.assertIn("log launch 09:30:00.250 in GPTCompat16.log", text)
        self.assertIn("first failed site: 09:30:02.000 +2.750 M fatal API: $s7SwiftUI4ViewPAAE6sample", text)
        self.assertIn("libGPTCompat16.dylib         +0x10", text)
        self.assertIn("CGF                          +0x2c9eb0", text)
        self.assertIn("MAIN                         +0x500", text)
        self.assertIn("__exceptionPreprocess+4", text)
        # The older launch with its own failure stays a separate, unpaired record.
        self.assertIn("== log-only incident 08:00:00.100 in GPTCompat16.prev.log", text)

    def test_log_without_report(self):
        text = self.run_on({"GPTCompat16.log": LOG_NOW})
        self.assertIn("== log-only incident 09:30:00.250", text)
        self.assertIn("no crash report paired", text)

    def test_hang_and_no_record(self):
        text = self.run_on({"ChatGPT-2026-12-26-120000.ips": ips(
            "2026-12-26 12:00:00.0000 +0900", "2026-12-26 12:00:20.0000 +0900",
            dict(termination=dict(namespace="FRONTBOARD", code=0x8BADF00D)))})
        self.assertIn("hang: watchdog", text)
        self.assertIn("none paired by launch time and version. Uncertain", text)
        self.assertIn("no crash report and no failure line", self.run_on({"GPTCompat16.log": LOG_NOW.splitlines()[0]}))

    def test_early_loader_never_pairs_previous_with_same_clock(self):
        out = self.run_on({"GPTCompat16.log": LOG_NOW, "same.ips": ips(
            "2026-12-26 09:30:00.2500 +0900", "2026-12-26 09:30:00.8000 +0900",
            dict(termination=dict(namespace="DYLD", code=4, details=["private-value"])))})
        self.assertIn("The loader stopped", out)
        self.assertNotIn("private-value", out)
        self.assertIn("log-only incident", out)

    def test_epoch_and_uuid_identify_one_launch_across_rotation(self):
        stamp = "2026-12-26 09:30:00.1000 +0900"
        when = round(incident.dt.datetime.strptime(stamp, "%Y-%m-%d %H:%M:%S.%f %z").timestamp()*1000)
        marker = (f"09:30:00.260 +0.160 M incident start_ms={when} MAIN={IMAGES[0]['uuid']}"
                  f" CGF={IMAGES[1]['uuid']} compat={IMAGES[2]['uuid']}\n")
        note = ("09:30:02.250 +2.150 M library ref=files.grid site=CGF+0x123 kind=1 rewrite=0\n"
                "09:30:02.400 +2.300 T39 type miss=other site=CGF+0xabcd kind=12 rewrite=1\n")
        launch = LOG_NOW.splitlines()[0] + "\n" + marker
        files = {"GPTCompat16.prev.log": launch.replace(str(when), str(when-86400000)) + launch,
                 "GPTCompat16.log": "---- rotated: earlier log ----\n" + note + "private-value\n",
                 "now.ips": ips(stamp, "2026-12-26 09:30:03.0000 +0900",
                                dict(termination=dict(namespace="SIGNAL", code=11)))}
        out = self.run_on(files)
        self.assertIn("log launch 09:30:00.250 in GPTCompat16.prev.log (gap 0.0 s)", out)
        self.assertIn("library ref=files.grid site=CGF+0x123", out)
        self.assertIn("type miss=other site=CGF+0xabcd", out)
        self.assertNotIn("private-value", out)
        files["GPTCompat16.prev.log"] = files["GPTCompat16.prev.log"].replace(IMAGES[2]["uuid"], IMAGES[0]["uuid"])
        out = self.run_on(files)
        self.assertIn("none paired", out)
        self.assertIn("unpaired type observations", out)

    def test_type_ref_alone_is_not_a_crash(self):
        out = self.run_on({"GPTCompat16.log": LOG_NOW.splitlines()[0] + "\n"
                           "09:30:01.700 +1.700 M library ref=images.screen site=CGF+0xc1 kind=1 rewrite=0\n"})
        self.assertIn("unpaired type observations", out)
        self.assertIn("no crash report and no failure line", out)
        self.assertNotIn("log-only incident", out)

    def test_bundle_and_library_return_site(self):
        body = dict(bundleInfo=dict(CFBundleIdentifier="com.openai.chat"),
                    faultingThread=0, threads=[dict(frames=[dict(imageIndex=1, imageOffset=0x31b1150)])])
        raw = ips("2026-12-26 09:30:00.1000 +0900", "2026-12-26 09:30:05.1000 +0900", body)
        result = self.run_on({"GPTCompat16.log": LOG_NOW, "one.ips": raw,
                              "other.ips": raw.replace("com.openai.chat", "org.other")})
        self.assertIn("crash reports: 1", result)
        self.assertIn("Library candidate site CGF+0x31b114c", result)
        self.assertNotIn("other.ips", result)
        self.assertNotIn("Library candidate", self.run_on({"wrong.ips": raw.replace("1.2026.342", "1.2026.328")}))

    def test_version_mismatch_is_not_paired(self):
        other = LOG_NOW.replace("app=1.2026.342", "app=1.2026.328")
        text = self.run_on({"GPTCompat16.log": other, "ChatGPT-1.ips": ips(
            "2026-12-26 09:30:00.1000 +0900", "2026-12-26 09:30:02.2000 +0900",
            dict(termination=dict(namespace="SIGNAL", code=11)))})
        self.assertIn("none paired by launch time and version", text)


if __name__ == "__main__":
    unittest.main()
