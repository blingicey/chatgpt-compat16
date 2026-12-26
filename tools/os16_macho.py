"""Read the arm64 slice of standalone Mach-O images, without a host SDK.

The system inventory contains names only. LC_REEXPORT_DYLIB and per-symbol
forwarders are different edges. Neither is flattened into the direct exports.
"""
import argparse
import gzip
import json
import mmap
import os
from pathlib import Path
import struct

ARM64 = 0x0100000C
COMPAT = ("libGPTCompat16", "libswiftObservation", "libswiftSynchronization")


def arm_offset(b):
    if len(b) < 32:
        return None
    magic, count = struct.unpack_from(">II", b)
    if magic == 0xCFFAEDFE and struct.unpack_from("<I", b, 4)[0] == ARM64:
        return 0
    if magic in (0xCAFEBABE, 0xCAFEBABF) and count <= 64:
        fmt = ">IIIII" if magic == 0xCAFEBABE else ">IIQQII"
        for i in range(count):
            cpu, subtype, off = struct.unpack_from(fmt, b, 8 + i * struct.calcsize(fmt))[:3]
            if cpu == ARM64 and b[off:off+4] == b"\xcf\xfa\xed\xfe":
                return off
    return None


def string(b, p, end):
    i = b.find(b"\0", p, end)
    if i < 0:
        raise ValueError("unterminated Mach-O string")
    return b[p:i].decode("utf8", "replace"), i + 1


def uleb(b, p):
    value = 0
    for shift in range(0, 70, 7):
        byte = b[p]
        p += 1
        value |= (byte & 127) << shift
        if byte < 128:
            return value, p
    raise ValueError("invalid LEB128")


def library(loads, ordinal):
    return loads[ordinal - 1][0] if ordinal > 0 else str(ordinal)


def trie_exports(trie, loads, absolute=None):
    direct, forwarded = [], []
    stack = [(0, "")]
    while stack:
        p, name = stack.pop()
        size, p = uleb(trie, p)
        children = p + size
        if size:
            flags, p = uleb(trie, p)
            if flags & 8:  # EXPORT_SYMBOL_FLAGS_REEXPORT
                index, p = uleb(trie, p)
                other, _ = string(trie, p, children)
                forwarded.append([name, library(loads, index), other or name])
            else:
                if flags & 3 == 2 and absolute is not None:
                    absolute[name], _ = uleb(trie, p)
                direct.append(name)
        n, p = trie[children], children + 1
        for _ in range(n):
            suffix, p = string(trie, p, len(trie))
            offset, p = uleb(trie, p)
            if not offset:
                raise ValueError("empty export trie child offset")
            stack.append((offset, name + suffix))
    return direct, forwarded


def chained_imports(data, loads):
    version, _, start, pool, count, fmt, compression = struct.unpack_from("<7I", data)
    if version or compression or fmt not in (1, 2, 3):
        raise ValueError("unsupported chained imports")
    bits, stride, shift = {1: (8, 4, 9), 2: (8, 8, 9), 3: (16, 16, 32)}[fmt]
    for i in range(count):
        v = struct.unpack_from("<Q" if fmt == 3 else "<I", data, start + i * stride)[0]
        ordinal = v & ((1 << bits) - 1)
        if ordinal > (1 << bits) - 16:
            ordinal -= 1 << bits
        name, _ = string(data, pool + (v >> shift), len(data))
        yield ["W" if (v >> bits) & 1 else "S", library(loads, ordinal), name]


def classic_imports(data, loads):
    # Regular and lazy bind streams. Weak *definitions* coalesced by the
    # separate weak_bind stream are not additional undefined imports.
    p = ordinal = flags = 0
    name = ""
    while p < len(data):
        op, arg = data[p] & 0xF0, data[p] & 15
        p += 1
        if op == 0:
            ordinal = flags = 0
            name = ""
        elif op == 0x10:
            ordinal = arg
        elif op == 0x20:
            ordinal, p = uleb(data, p)
        elif op == 0x30:
            ordinal = arg - 16 if arg else 0
        elif op == 0x40:
            flags = arg
            name, p = string(data, p, len(data))
        elif op == 0x50:
            continue
        elif op in (0x60, 0x70, 0x80):
            _, p = uleb(data, p)
        elif op in (0x90, 0xA0, 0xB0, 0xC0):
            if op in (0xA0, 0xC0):
                _, p = uleb(data, p)
            if op == 0xC0:
                _, p = uleb(data, p)
            yield ["W" if flags & 1 else "S", library(loads, ordinal), name]
        else:
            raise ValueError(f"unsupported bind opcode {op:#x}")


def read_image(b, base, system):
    kind, ncmds, sizeofcmds = struct.unpack_from("<III", b, base + 12)
    if kind not in ((6, 9) if system else (2, 6, 8, 9)):
        return None
    rec = dict(id="", minos="", loads=[], paths=[], rpaths=[], reexports=[], aliases=[], exports=[])
    loads = rec["loads"]
    trie = fixups = symtab = None
    streams = []
    p = base + 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", b, p)
        if size < 8 or p + size > base + 32 + sizeofcmds:
            raise ValueError("bad load command")
        if cmd in (12, 13, 0x80000018, 0x8000001C, 0x8000001F, 0x80000023, 0x20):
            start = p + struct.unpack_from("<I", b, p + 8)[0]
            name, _ = string(b, start, p + size)
            if cmd == 13:
                rec["id"] = name
            elif cmd == 0x8000001C:
                rec["rpaths"].append(name)
            else:
                loads.append([name, "W" if cmd == 0x80000018 else "S"])
                if cmd == 0x8000001F:
                    rec["reexports"].append(name)
        elif cmd in (0x32, 0x25):
            if cmd == 0x32 and not system:  # LC_BUILD_VERSION distinguishes devices from arm64 simulators.
                rec["build_platform"] = struct.unpack_from("<I", b, p + 8)[0]
            v = struct.unpack_from("<I", b, p + (12 if cmd == 0x32 else 8))[0]
            rec["minos"] = f"{v >> 16}.{(v >> 8) & 255}.{v & 255}"
        elif cmd in (0x22, 0x80000022):
            fields = struct.unpack_from("<10I", b, p + 8)
            streams = [fields[2:4], fields[6:8]]
            trie = fields[8:]
        elif cmd == 0x80000033:
            trie = struct.unpack_from("<II", b, p + 8)
        elif cmd == 0x80000034:
            fixups = struct.unpack_from("<II", b, p + 8)
        elif cmd == 2:
            symtab = struct.unpack_from("<4I", b, p + 8)
        p += size

    def block(pos, size):
        if base + pos + size > len(b):
            raise ValueError("truncated linkedit")
        return b[base + pos:base + pos + size]

    if trie and trie[1]:
        rec["exports"], rec["aliases"] = trie_exports(block(*trie), loads, rec.setdefault("absolute", {}))
    elif not trie and symtab:
        syms, count, strings, length = symtab
        for i in range(count):
            idx, typ = struct.unpack_from("<IB", b, base + syms + i * 16)
            if typ & 0xF1 == 1 and typ & 0xE in (2, 14):  # external ABS or SECT
                rec["exports"].append(string(b, base + strings + idx, base + strings + length)[0])
    if system:
        if not rec["id"]:
            raise ValueError("missing LC_ID_DYLIB")
        del rec["rpaths"]
    elif fixups:
        rec["imports"] = list(chained_imports(block(*fixups), loads))
    elif streams:
        rec["imports"] = [row for s in streams for row in classic_imports(block(*s), loads)]
    elif loads:
        raise ValueError("missing bind information")
    else:
        rec["imports"] = []
    return rec


def scan(path, system=False):
    with open(path, "rb") as f:
        if f.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
            return None
        with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as b:
            base = arm_offset(b)
            return read_image(b, base, system) if base is not None else None


def runtime_images(root):
    root = root.resolve(strict=True)
    # Do not traverse symlinks out of the simulator.
    aliases, images = {}, {}
    def fail(error):
        raise error
    for folder, _, files in os.walk(root, onerror=fail):
        for filename in files:
            path = Path(folder, filename)
            if path.is_symlink():
                link = os.readlink(path)
                target = ((root / link[1:]) if link.startswith("/") else path.parent / link).resolve()
                if root in target.parents:
                    aliases.setdefault(target, []).append("/" + path.relative_to(root).as_posix())
                continue
            if not path.is_file():
                continue
            try:
                rec = scan(path, system=True)
            except Exception as exc:
                raise RuntimeError(f"{path}: {exc}") from exc
            if rec:
                images.setdefault(rec["id"], []).append((path, rec))
    if len(images) < 100 or not any(k.endswith("/SwiftUI.framework/SwiftUI") for k in images):
        raise ValueError(f"incomplete arm64 RuntimeRoot: {len(images)} libraries")
    for install, candidates in sorted(images.items()):
        # Never merge exports of nested copies into the system install name.
        path, rec = min(candidates, key=lambda item: (
            item[0] != root / install.lstrip("/"), len(str(item[0])), str(item[0])))
        paths = ["/" + path.relative_to(root).as_posix(), *aliases.get(path, ())]
        rec["paths"] = sorted(set(paths) - {install})
        yield rec
        for other, alt in candidates:
            if other != path:
                alt["install_name"] = install
                alt["id"] = "/" + other.relative_to(root).as_posix()
                alt["paths"] = sorted(aliases.get(other, ()))
                yield alt


def inventories(output, header, images):
    n = symbols = 0
    with gzip.open(output, "wt", encoding="utf8", newline="\n", compresslevel=5) as out:
        print(json.dumps(dict(format=1, **header)), file=out)
        for rec in images:
            n += 1
            symbols += len(rec["exports"]) + len(rec["aliases"])
            if "imports" in rec:
                print(rec["id"], "imports", len(rec["imports"]), "exports", len(rec["exports"]))
            print(json.dumps(rec, ensure_ascii=False, separators=(",", ":")), file=out)
    print(header, "arm64 images", n, "exports including forwards", symbols)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    sub = ap.add_subparsers(dest="command", required=True)
    rt = sub.add_parser("runtime")
    rt.add_argument("root", type=Path)
    rt.add_argument("version")
    rt.add_argument("build")
    rt.add_argument("out", type=Path)
    cc = sub.add_parser("compat")
    cc.add_argument("directory", type=Path)
    cc.add_argument("--platform", choices=("iphoneos", "iphonesimulator"), default="iphoneos")
    cc.add_argument("--out", type=Path)
    a = ap.parse_args()
    if a.command == "runtime":
        inventories(a.out, dict(runtime=a.version, build=a.build), runtime_images(a.root))
    else:
        inventories(a.out or a.directory / "compat.jsonl.gz", dict(platform=a.platform),
                    (scan(a.directory / (name + ".dylib")) for name in COMPAT))
