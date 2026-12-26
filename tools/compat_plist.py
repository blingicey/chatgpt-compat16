"""Check the source app read-only or edit staged plists (app first, then frameworks)."""
import argparse
import plistlib
import re
import sys
from pathlib import Path


def update(raw, build=None):
    fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
    data = plistlib.loads(raw)
    if int(str(data.get("MinimumOSVersion", "0")).split(".")[0]) > 16:
        data["MinimumOSVersion"] = "16.0"
    if build is not None:
        data.update(UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True,
                    GPTCompat16Build=build)
        for key in ("GPTCompat16ObsDyn", "GPTCompat16ObsUnmask", "GPTCompat16ObsPump"):
            data.setdefault(key, True)
    return plistlib.dumps(data, fmt=fmt, sort_keys=False)


def app_version(raw, config):
    data = plistlib.loads(raw)
    for field, key in (("CFBundleIdentifier", "BUNDLE_ID"), ("CFBundleExecutable", "EXE"),
                       ("CFBundleShortVersionString", "VERSION")):
        if config.get(key) and data.get(field) != config[key]:
            raise ValueError(f"{field} does not match {config['APP_ID']} ({config[key]})")
    version = data.get("CFBundleShortVersionString", "")
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version):
        raise ValueError("Invalid CFBundleShortVersionString for package filename")
    return version


if __name__ == "__main__":
    # The packager runs Python with -I, so the sibling module isn't on sys.path.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from app_profile import profile

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", help="Profile name (default: APP, then chatgpt328)")
    parser.add_argument("--check", type=Path, metavar="PLIST",
                        help="Validate an app plist and print its version without editing it")
    parser.add_argument("args", nargs="*", metavar="TAG DATE APP_PLIST [FRAMEWORK_PLIST ...]")
    args = parser.parse_args()
    if args.check and args.args or not args.check and len(args.args) < 3:
        parser.error("Expected --check PLIST or TAG DATE APP_PLIST [FRAMEWORK_PLIST ...]")
    app_plist = args.check or Path(args.args[2])
    try:
        version = app_version(app_plist.read_bytes(), profile(args.app))
    except ValueError as error:
        parser.error(str(error))
    if args.check:
        print(version)
    else:
        tag, date, *files = args.args
        for index, path in enumerate(map(Path, files)):
            path.write_bytes(update(path.read_bytes(), None if index else f"{tag} {date}"))
