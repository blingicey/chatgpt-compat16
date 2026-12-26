"""Keep simulator automation output limited to test evidence in public CI."""
import os
import re
from pathlib import Path
import sys


def evidence(source, name, *, suppress_urls=False):
    for line in source:
        # The app and the system write unrelated telemetry and identities here.
        if name in ("stderr.txt", "stdout.txt", "log.txt") and not any(
            key in line for key in ("[GPTCompat16]", "[route]", "Symbol not found:",
                                    "Library not loaded:", "Missing symbol called:",
                                    "failed to demangle", "could not demangle",
                                    "Swift runtime failure", "TypeDecoder", "dyld[")
        ):
            continue
        if "[lazydump]" in line or "[vd]" in line:
            continue
        if re.search(r"(?i)(?:bearer\s|set-cookie|authorization:|password[:=]|api[_-]?key[:=]|"
                     r"access[_-]?token[:=]|refresh[_-]?token[:=]|[?&](?:code|token)=)", line):
            continue
        line = re.sub(r"(?i)\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b", "<uuid>", line)
        line = re.sub(r"\b[\w.+-]+@[\w.-]+\.[\w.-]+\b", "<address>", line)
        line = re.sub(r"(?i)(https?://[^\s?#]+)[?#][^ \t\n]+", r"\1", line)
        if suppress_urls:
            line = re.sub(r"(?i)\b[a-z][a-z0-9+.\-]*://\S+", "<url>", line)
        yield line


if __name__ == "__main__":
    raw, result = map(Path, sys.argv[1:3])
    # Count diagnostics before reducing the app logs. No free-form text.
    warnings = ("Unbalanced calls", "AttributeGraph: cycle", "Swift runtime failure",
                "failed to demangle", "Fatal error", "unrecognized selector", "Library not loaded:")
    counts = dict.fromkeys(warnings, 0)
    for name in ["stdout.txt", "stderr.txt", "log.txt"]:
        if (raw/name).is_file():
            with (raw/name).open(errors="replace") as source:
                for line in source:
                    for warning in warnings:
                        counts[warning] += int(warning in line)
    (result/"warning_counts.tsv").write_text("".join(f"{k}\t{v}\n" for k,v in counts.items()))
    for name in ["stdout.txt", "stderr.txt", "log.txt", "sample.txt", "images.txt", "concurrency.txt"]:
        if (raw/name).is_file():
            with (raw/name).open(errors="replace") as src, (result/name).open("w") as dst:
                dst.writelines(evidence(src, name, suppress_urls=os.environ.get('APP') == 'claude'))
