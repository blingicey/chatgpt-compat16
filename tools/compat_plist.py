"""Edit only the staged plists. The first is the app, the rest are frameworks."""
import plistlib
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


if __name__ == "__main__":
    tag, date, *files = sys.argv[1:]
    if not files:
        sys.exit('Missing staged app plist')
    for index, path in enumerate(map(Path, files)):
        path.write_bytes(update(path.read_bytes(), None if index else f"{tag} {date}"))
