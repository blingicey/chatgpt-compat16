"""Sample a simulator's main thread during a missed heartbeat. No raw traces in artifacts."""
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def capture(pid, out):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "sample"
        start = time.monotonic()
        try:
            rc = subprocess.run(["/usr/bin/sample", pid, "1", "10", "-file", str(path)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=40).returncode
        except subprocess.TimeoutExpired:
            print("sample timeout", file=out)
            return
        print(f"sample rc={rc} elapsed={time.monotonic()-start:.3f}", file=out)
        if rc or not path.exists():
            return
        main = False
        for line in path.read_text(errors="replace").splitlines():
            if "Thread_" in line:
                if main:
                    break
                main = "com.apple.main-thread" in line or "DispatchQueue_" not in line
            if main and " (in " in line and not re.search(r"://|@|[/\\]", line):
                print(line.split("  [0x")[0][:360], file=out)


def watch(pid, stderr, output):
    assert pid.isdecimal() and int(pid) > 1
    with open(output, "w", buffering=1) as out, open(stderr, errors="ignore") as stream:
        last = tick = time.monotonic()
        beat = None
        samples = 0
        print("watch started", file=out)
        while True:
            os.kill(int(pid), 0)
            now = time.monotonic()
            if now - tick > 1:
                print(f"runner gap={now-tick:.3f}", file=out)
            tick = now
            for value in re.findall(r"\[main-watch\] ([0-9]+[.][0-9]+)", stream.read()):
                stamp = float(value)
                if beat is None or stamp - beat > 1.5:
                    print(f"heartbeat={stamp} previous={beat}", file=out)
                last, beat, samples = now, stamp, 0
            if beat and now - last > 1.5 + samples * 7 and samples < 3:
                print(f"last={beat} delay={now-last:.3f} time={time.strftime('%H:%M:%S', time.gmtime())}", file=out)
                capture(pid, out)
                samples += 1
                tick = time.monotonic()
            time.sleep(0.2)


if __name__ == "__main__":
    watch(*sys.argv[1:])
