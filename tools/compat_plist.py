"""Check the source app read-only or edit staged plists (app first, then frameworks)."""
import argparse
import plistlib
import re
import sys
from pathlib import Path


def copy_legacy_usage(data):
    for kind in ("Calendars", "Reminders"):
        text = data.get(f"NS{kind}FullAccessUsageDescription")
        if isinstance(text, str) and text.strip():
            data.setdefault(f"NS{kind}UsageDescription", text)


def update(raw, build=None, *, legacy_usage=False, keep_document_policy=False, minimum=None):
    fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
    data = plistlib.loads(raw)
    if minimum:
        data["MinimumOSVersion"] = minimum
    elif int(str(data.get("MinimumOSVersion", "0")).split(".")[0]) > 16:
        data["MinimumOSVersion"] = "16.0"
    if legacy_usage:
        copy_legacy_usage(data)
    if build is not None:
        if not keep_document_policy:
            data.update(UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True)
        data["GPTCompat16Build"] = build
        for key in ("GPTCompat16ObsDyn", "GPTCompat16ObsUnmask", "GPTCompat16ObsPump"):
            data.setdefault(key, True)
    return plistlib.dumps(data, fmt=fmt, sort_keys=False)


def stage(files, config, build=None):
    legacy = config.get("COPY_LEGACY_USAGE") == "1"
    for index, path in enumerate(files):
        path.write_bytes(update(path.read_bytes(), None if index else build,
                                minimum="16.2" if config.get("APP_ID") == "claude" and not index else None,
                                legacy_usage=legacy and index == 0,
                                keep_document_policy=config.get("KEEP_DOCUMENT_POLICY") == "1"))
    if legacy:
        for path in files[0].parent.glob("*.lproj/InfoPlist.strings"):
            raw = path.read_bytes()
            data = plistlib.loads(raw)
            size = len(data)
            copy_legacy_usage(data)
            if len(data) != size:
                fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML
                path.write_bytes(plistlib.dumps(data, fmt=fmt, sort_keys=False))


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
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--simulator", action="store_true", help="Stage plists without a device tag or date")
    mode.add_argument("--check", type=Path, metavar="PLIST",
                        help="Validate an app plist and print its version without editing it")
    parser.add_argument("args", nargs="*", metavar="TAG DATE APP_PLIST [FRAMEWORK_PLIST ...]")
    args = parser.parse_args()
    first = 0 if args.simulator else 2
    if args.check and args.args or not args.check and len(args.args) <= first:
        parser.error("Expected --check PLIST or [TAG DATE | --simulator] APP_PLIST [FRAMEWORK_PLIST ...]")
    app_plist = args.check or Path(args.args[first])
    try:
        config = profile(args.app)
        version = app_version(app_plist.read_bytes(), config)
    except ValueError as error:
        parser.error(str(error))
    if args.check:
        print(version)
    else:
        stage(list(map(Path, args.args[first:])), config,
              None if args.simulator else " ".join(args.args[:2]))
