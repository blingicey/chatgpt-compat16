"""Watch the survey checkpoint rather than simulator console lifetime.

A process which exits inside a dylib initializer can leave simctl --console
waiting even when the next item is already ready to run.
"""
from pathlib import Path
import subprocess
import sys
import time

from app_profile import profile


def launch(udid, folder):
    status = Path(folder) / "survey_status.txt"
    log = Path(folder) / "survey_log.txt"
    offset = log.stat().st_size if log.exists() else 0
    prev = status.stat().st_mtime_ns if status.exists() else 0
    cmd = ["xcrun", "simctl"]
    bundle_id = profile()["BUNDLE_ID"]
    with subprocess.Popen(cmd + ["launch", "--terminate-running-process", udid, bundle_id],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as client:
        start = time.monotonic()
        try:
            while True:
                time.sleep(0.25)
                if status.exists() and status.stat().st_mtime_ns != prev:
                    if status.read_text().startswith(("DONE", "BROKEN", "PARTIAL", "BUDGET")):
                        return
                if log.exists() and log.stat().st_size > offset:
                    with log.open("rb") as f:
                        f.seek(offset)
                        if b"[survey-exit]" in f.read():
                            return
                elif time.monotonic() - start > 12:
                    print("survey startup not observed")
                    break
                if time.monotonic() - start > 95:
                    print("survey timeout")
                    break
            try:
                subprocess.run(cmd + ["terminate", udid, bundle_id], timeout=6, capture_output=True)
            except subprocess.TimeoutExpired:
                print("simctl terminate timeout")
        finally:
            if client.poll() is None:
                try:
                    client.wait(timeout=0.6)
                except subprocess.TimeoutExpired:
                    client.kill()


if __name__ == "__main__":
    launch(*sys.argv[1:])
