"""Read the local SDK only. Emit a bounded protocol/ABI checklist, not SDK text.

Usage: python3 tools/border_sdk_probe.py "$SDK" "$TRIPLE" "$B/fake"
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
EXPECTED = {
    "path-bridge", "path", "role", "sizeThatFits", "_makeAnimatable",
    "_makeView", "_makeViewList", "_viewListCount", "body",
    "animatableDatavM", "animatableDatavg", "animatableDatavs",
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


def requirement(symbol):
    if symbol in ("cc_check_path", "g16_border_make_path"):
        return "path-bridge"
    # Exclude the existing CGFloat/Double witnesses in the very same module.
    if not symbol.endswith("TW") or not ("ABIProbe" in symbol or "17ButtonBorderShape" in symbol):
        return None
    if "14animatableData" in symbol:
        return "animatableData" + symbol[-4:-2]
    for key, name in (("4path2in", "path"), ("4role", "role"), ("12sizeThatFits", "sizeThatFits"),
                      ("5value6inputs", "_makeAnimatable"), ("4List4view6inputs", "_makeViewList"),
                      ("4view6inputs", "_makeView"), ("14_viewListCount", "_viewListCount"),
                      ("4body", "body")):
        if key in symbol:
            return name
    return None


def signatures(ir):
    """Compare only parameter lowering and ABI flags. Type identity, layout,
    actual return storage and invocation still need the simulator tests.
    """
    result = {}
    for line in ir.splitlines():
        if not line.startswith(("define ", "declare ")) or "swiftcc " not in line:
            continue
        name = re.search(r'@"?([^"(]+)"?\(', line)
        key = requirement(name[1]) if name else None
        if not key:
            continue
        signature = re.sub(r"sret\([^)]*\)", "sret", line)
        words = re.findall(r"\b(?:sret|swiftself|swifterror|ptr|void|float|double|i1|i8|i16|i32|i64|i128)\b",
                           signature)
        result[key] = ",".join(words)
    return result


def report_lowering(sdk, sim, fake):
    target = "arm64-apple-ios16.0" + ("-simulator" if sim else "")
    cmd = ["xcrun", "swiftc", "-sdk", str(sdk), "-target", target, "-swift-version", "5",
           "-module-name", "BorderProbe", "-parse-as-library", "-O", "-wmo",
           "-enable-library-evolution", "-emit-ir", "-o", "-", "-"]
    proc = subprocess.run(cmd, input=SWIFT, text=True, capture_output=True, timeout=60)
    if proc.returncode:
        print("border-sdk compiler probe unavailable", proc.returncode)
        return 2
    actual = signatures(proc.stdout)
    # Compile the actual conformance implementation in isolation. This is an
    # IR-only check on both arm64 targets. No probe object is linked.
    source = Path(__file__).resolve().parents[1] / "shim/conf/Conformances.swift"
    flags = ["-I", str(fake), "-module-cache-path", str(fake.parent / "mcache")]
    proc = subprocess.run(cmd[:-1] + flags + [str(source)], text=True, capture_output=True, timeout=60)
    if proc.returncode:
        print("border-sdk minimal interface unavailable", proc.returncode)
        return 2
    minimal = signatures(proc.stdout)
    matched = 0
    for key in sorted(EXPECTED | actual.keys() | minimal.keys()):
        ok = key in actual and actual[key] == minimal.get(key)
        matched += int(ok)
        print("border-sdk", key, "native=" + actual.get(key, "absent"),
              "minimal=" + ("same" if ok else minimal.get(key, "absent")))
    # iOS 16 Shape has 3 methods. View and Animatable each have 4 methods
    # including the modify accessor. Also compare the Path return bridge.
    print("border-sdk lowering", matched, "of 12", "native", len(actual), "minimal", len(minimal))
    if actual.keys() != EXPECTED or minimal.keys() != EXPECTED:
        print("border-sdk missing or unexpected signature, cannot verify ABI")
        return 2
    if matched != len(EXPECTED):
        print("border-sdk signature mismatch")
        return 1
    return 0


def run(sdk, triple, fake):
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
    return report_lowering(sdk, sim, fake)


if __name__ == "__main__":
    try:
        sys.exit(run(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3])))
    except (IndexError, OSError, UnicodeError, subprocess.SubprocessError) as error:
        print("border-sdk probe unavailable", type(error).__name__)
        sys.exit(2)
