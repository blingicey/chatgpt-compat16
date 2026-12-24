"""Read the local SDK only. Emit a bounded protocol/ABI checklist, not SDK text.

Optional: python3 tools/border_sdk_probe.py "$SDK" "$TRIPLE"
No source files, runtime libraries or applications are generated or altered.
"""
from pathlib import Path
import re
import subprocess
import sys


METHODS = {
    "Shape": ("path", "role", "sizeThatFits", "layoutDirectionBehavior"),
    "View": ("_makeView", "_makeViewList", "_viewListCount", "Body", "body"),
    "Animatable": ("AnimatableData", "animatableData", "_makeAnimatable"),
}
SWIFT = """
import SwiftUI
@_silgen_name("cc_check_path")
public func probePath(_ rect: CGRect) -> Path {
    RoundedRectangle(cornerRadius: 8, style: .continuous).path(in: rect)
}
public struct BorderABIProbe: Shape {
    public nonisolated func path(in rect: CGRect) -> Path { probePath(rect) }
}
"""


def modifiers(line):
    found = [s for s in ("MainActor", "preconcurrency", "nonisolated", "static", "mutating")
             if re.search(r"\b" + s + r"\b", line)]
    return "+".join(found) or "plain"


def report_interface(text):
    for proto, methods in METHODS.items():
        match = re.search(r"^([^\n]*?\bpublic protocol " + proto + r"\b[^\n]*?)\{(.*?)^\}",
                          text, re.M | re.S)
        if not match:
            continue
        head, decl = match.groups()
        bases = re.findall(r"\b(?:View|Animatable|Sendable|Copyable|Escapable|Equatable|Hashable)\b",
                           head.split("public protocol " + proto, 1)[-1])
        order = []
        for line in decl.splitlines():
            m = re.search(r"\b(?:func|var|associatedtype) (\w+)", line)
            if m:
                name = m[1] if m[1] in methods else "other"
                order.append(name + "=" + modifiers(line))
        print("border-sdk", proto, modifiers(head), "bases=" + ",".join(bases),
              "decl=" + ",".join(order))
    for name in ("Path", "_ShapeView", "RoundedRectangle", "ProposedViewSize", "EmptyAnimatableData",
                 "_GraphValue", "_ViewInputs", "_ViewOutputs", "_ViewListInputs", "_ViewListOutputs",
                 "_ViewListCountInputs", "ShapeRole"):
        match = re.search(r"^([^\n]*?\bpublic (?:struct|enum) " + name + r"\b[^\n]*)", text, re.M)
        if match:
            print("border-sdk", name, "frozen=" + str("@frozen" in match[1]))


def report_lowering(sdk, sim):
    target = "arm64-apple-ios16.0" + ("-simulator" if sim else "")
    cmd = ["xcrun", "swiftc", "-sdk", str(sdk), "-target", target, "-swift-version", "5",
           "-module-name", "BorderProbe", "-parse-as-library", "-O", "-wmo",
           "-enable-library-evolution", "-emit-ir", "-o", "-", "-"]
    proc = subprocess.run(cmd, input=SWIFT, text=True, capture_output=True, timeout=60)
    if proc.returncode:
        print("border-sdk compiler probe unavailable", proc.returncode)
        return
    for line in proc.stdout.splitlines():
        if not line.startswith("define ") or "swiftcc " not in line:
            continue
        name = re.search(r'@"?([^"(]+)"?\(', line)
        if not name:
            continue
        sym = name[1]
        if sym != "cc_check_path" and not ("BorderProbe" in sym and sym.endswith("TW")):
            continue
        flags = [s for s in ("sret", "swiftself", "swifterror") if s in line]
        print("border-sdk", sym[:110], "indirect=" + ",".join(flags),
              "double=" + str(line.count("double")), "ptr=" + str(line.count("ptr")))


def run(sdk, triple):
    root = sdk / "System/Library/Frameworks"
    sim = triple.endswith("-simulator")
    for module in ("SwiftUICore", "SwiftUI"):
        path = root / (module + ".framework") / "Modules" / (module + ".swiftmodule")
        options = [path / (t + ".swiftinterface")
                   for t in (triple, triple.replace("arm64-", "arm64e-"))]
        interface = next((p for p in options if p.is_file()), None)
        if interface:
            print("border-sdk interface", module, interface.name)
            report_interface(interface.read_text(encoding="utf-8"))
    report_lowering(sdk, sim)


if __name__ == "__main__":
    try:
        run(Path(sys.argv[1]), sys.argv[2])
    except (IndexError, OSError, UnicodeError, subprocess.SubprocessError) as error:
        print("border-sdk optional probe unavailable", type(error).__name__)
