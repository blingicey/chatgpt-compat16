"""One data-only subset of shell assignments shared by Bash, Python and PowerShell."""
import argparse
import json
import os
from pathlib import Path
import re
import shlex

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = "chatgpt328"
REQUIRED = {"APP_ID", "BUNDLE", "EXE", "BUNDLE_ID", "ASSET_TAG", "BINARIES"}
FLAGS = {"COPY_LEGACY_USAGE", "KEEP_DOCUMENT_POLICY", "SKIP_SWIFTUI_VIEWDEBUG", "SIM_APP_GROUPS"}


def binaries(values):
    result = {}
    for entry in values["BINARIES"].split():
        key, _, path = entry.partition("=")
        if not re.fullmatch(r"[A-Za-z0-9_]+", key) or key in result:
            raise ValueError(f"Invalid or repeated binary key {key!r}")
        if not all(re.fullmatch(r"[A-Za-z0-9_+@-][A-Za-z0-9_.+@-]*", p)
                   for p in path.split("/")) or path in result.values():
            raise ValueError(f"Invalid or repeated binary path {path!r}")
        result[key] = path
    if values["EXE"] not in result.values():
        raise ValueError("BINARIES must include the app executable")
    return result


def profile(app=None):
    if app is None:
        app = os.environ.get("APP") or DEFAULT
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", app):
        raise ValueError("Invalid APP")
    folder = Path("apps") / app
    values = {}
    for line in (ROOT / folder / "app.env").read_text(encoding="utf8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, _, raw = line.strip().partition("=")
        if key not in REQUIRED | FLAGS | {"VERSION", "OMIT_FRAMEWORKS", "SYMBOL_CATALOGS"} or key in values:
            raise ValueError(f"Invalid or repeated profile key {key!r}")
        if len(raw) >= 2 and raw[0] in "\"'" and raw[-1] == raw[0]:
            raw = raw[1:-1]
        elif " " in raw:
            raise ValueError(f"Quote the value of {key}")
        if key in FLAGS and raw not in ("0", "1"):
            raise ValueError(f"Invalid {key}")
        if key not in ("BINARIES", "OMIT_FRAMEWORKS", "SYMBOL_CATALOGS") and not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.+-]*", raw):
            raise ValueError(f"Invalid {key}")
        values[key] = raw
    if REQUIRED - values.keys() or values["APP_ID"] != app or not values["BUNDLE"].endswith(".app"):
        raise ValueError(f"Incomplete or mismatched profile for {app}")
    paths = binaries(values).values()
    for name in values.setdefault("OMIT_FRAMEWORKS", "").split():
        if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.+-]*\.framework", name) or any(
                p.lower().startswith(f"frameworks/{name.lower()}/") for p in paths):
            raise ValueError(f"Invalid or required framework {name!r}")
    for name in values.setdefault("SYMBOL_CATALOGS", "").split():
        if not re.fullmatch(r"(?:[A-Za-z0-9_][A-Za-z0-9_.+-]*/)*Assets\.car", name):
            raise ValueError(f"Invalid asset catalog {name!r}")
    return dict(values, APP=app, APP_DATA=(folder / "data").as_posix())


def reports():
    files = sorted(ROOT.glob("apps/*/data/report_*.txt"))
    if not files:
        raise ValueError("No app reports found")
    return files


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    values = profile(args.app)
    if args.json:
        print(json.dumps(values))
    else:
        for key, value in values.items():
            print(f"export {key}={shlex.quote(value)}")
