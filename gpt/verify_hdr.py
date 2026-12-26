"""Offline c1 vs c1b validation. Inputs are local only, no bundles are created."""
import argparse
from collections import Counter
from pathlib import Path
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools import app_profile, os16_device, os16_floor as floor, program_header

MAIN = floor.APP + "Claude"
REMAP = dict(zip(range(125, 130), (114, 121, 122, 123, 124)))


def require(ok, message):
    if not ok:
        raise ValueError(message)


def layout(original, old, new):
    """Account for every changed byte, including padding and the stale signature."""
    def u32(off):
        return struct.unpack_from("<I", new, off)[0]

    require(program_header.check_program(new) == (143, 16256), "c1b header")
    require(struct.unpack_from("<II", old, 16) == (148, 16544), "c1 header")
    require(original[16:24] == new[16:24], "original header size")
    expected = bytearray(old)
    expected[16:24] = original[16:24]
    expected[16256:16576] = original[16256:16576]
    require(not any(new[16256:28672]) and new[28672:32768] == old[28672:32768], "pack area")
    off, loads, first = 32, [], len(new)
    segments = []
    for _ in range(u32(16)):
        cmd, size = u32(off), u32(off + 4)
        require(original[off+4:off+8] == new[off+4:off+8], "cmdsize changed")
        if cmd == 0x19:
            name = new[off+8:off+24].rstrip(b"\0")
            segments.append(struct.unpack_from("<QQ", new, off + 40))
            if name == b"__LINKEDIT":
                link, length = segments[-1]
            for i in range(u32(off + 64)):
                start = u32(off + 72 + 80*i + 48)
                if start:
                    first = min(start, first)
        elif cmd in (12, 0x80000018):
            loads.append((off, size))
        elif cmd == 0x80000034:
            fix, fixsize = u32(off + 8), u32(off + 12)
        elif cmd == 0x1d:
            sig, sigsize = u32(off + 8), u32(off + 12)
        elif cmd == 0x80000028:
            require(u32(off + 8) == 32768, "entry point")
        off += size
    require(off == 16256 and first == 32768 and len(loads) == 124, "section or loads")
    require(link <= fix < fix + fixsize <= sig and sig % 16 == 0 and
            link + length == sig + sigsize == len(new) and original[sig:] == new[sig:] and
            struct.unpack_from(">I", new, sig)[0] == 0xfade0cc0, "signature placement")
    for old_ord, slot in REMAP.items():
        pos, size = loads[slot - 1]
        require(struct.unpack_from("<I", old, pos)[0] == 0x80000018, "not a weak source")
        cmd, prev_size = struct.unpack_from("<II", old, off)
        require(cmd == 12 and prev_size <= size, "c1 strong load")
        expected[pos:pos+size] = old[off:off+prev_size].ljust(size, b"\0")
        struct.pack_into("<I", expected, pos+4, size)
        off += prev_size
    require(off == 16576, "c1 additions")
    table, n = fix + u32(fix + 8), u32(fix + 16)
    require(u32(fix + 20) == 1 and n == 11882, "imports")
    for i in range(n):
        p = table + 4*i
        require(old[p] not in REMAP.values(), f"live source at {i}")
        expected[p] = REMAP.get(old[p], old[p])
    require(new == expected, "unexpected c1b byte changes")
    starts = fix + u32(fix + 4)
    sites = Counter()
    for seg in range(u32(starts)):
        delta = u32(starts + 4 + 4*seg)
        if not delta:
            continue
        base = starts + delta
        page, fmt, offset, _, count = struct.unpack_from("<HHQIH", new, base + 4)
        require(fmt in (2, 6) and segments[seg][0] == offset, "chain segment")
        for j in range(count):
            start = struct.unpack_from("<H", new, base + 22 + 2*j)[0]
            if start == 0xffff:
                continue
            page_at = offset + j*page
            p = page_at + start
            while True:
                require(p + 8 <= min(page_at + page, sum(segments[seg])), "chain outside page")
                raw = struct.unpack_from("<Q", new, p)[0]
                if raw >> 63:
                    ix = raw & 0xffffff
                    require(ix < n, "bad bind index")
                    sites[ix] += 1
                step = (raw >> 51) & 0xfff
                if not step:
                    break
                p += 4*step
    print(f"first={first} linkedit={link}+{length} signature={sig}+{sigsize} eof={len(new)}")
    print(f"bind sites={sum(sites.values())} indices={len(sites)}/{n}")
    for source, target in REMAP.items():
        indices = [i for i in range(n) if old[table + 4*i] == source]
        weak = sum(new[table + 4*i + 1] & 1 for i in indices)
        print(f"#{source} -> #{target}: S={len(indices)-weak} W={weak} sites={sum(sites[i] for i in indices)}")


def answers(images, path, probes):
    rows = floor.inventory(path)
    meta = next(rows)
    ns = floor.Namespace(MAIN, images, rows)
    host = probes[(meta["runtime"], meta["build"])]
    terminals = os16_device.host_reexports(ns.images)
    result = {}
    for owner, image in images.items():
        for lib, strength in image["loads"]:
            require(strength == "W" or ns.target(owner, lib), f"missing load {lib}")
        binds = []
        for strength, lib, sym in image["imports"]:
            hit = ns.bind(floor.Need(owner, strength, lib, sym))
            if lib in ("-2", "-3"):
                hits = {ns.provider(p, sym) for p in ns.closure(owner)
                        if sym in ns.symbols[p] or sym in ns.aliases[p]}
                require(hits == {hit}, f"ambiguous lookup {sym}")
            if not hit and lib == os16_device.SYSTEM and sym in host:
                match = os16_device.probe_match(host[sym], terminals)
                if match:
                    hit = match[0]
            require(hit or strength == "W", f"missing {owner} {lib} {sym}")
            binds.append((strength, lib, sym, hit))
        result[owner] = (binds, ns.closure(owner))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("original", "c1", "patched", "device", "inventory"):
        parser.add_argument("--" + key, required=True, type=Path)
    parser.add_argument("--libsystem", nargs=2, required=True, type=Path)
    a = parser.parse_args()
    layout(a.original.read_bytes(), (a.c1 / "Claude").read_bytes(), (a.patched / "MAIN.patched").read_bytes())
    after = floor.compat_images(a.device)
    for key in after:
        lib = Path(key).name
        require((a.device / lib).read_bytes() == (a.c1 / "Frameworks" / lib).read_bytes(), lib)
    before = after.copy()
    for key, rel in app_profile.binaries(app_profile.profile("claude")).items():
        src, dst = a.c1 / rel, a.patched / (key + ".patched")
        if key != "MAIN":
            require(src.read_bytes() == dst.read_bytes(), rel)
        before[floor.APP + rel] = floor.scan(src)
        after[floor.APP + rel] = floor.scan(dst)
    probes = os16_device.probes(a.libsystem)
    for version in ("16.2", "16.4"):
        path = a.inventory / ("os16-" + version) / "exports.jsonl.gz"
        baseline = answers(before, path, probes)
        candidate = answers(after, path, probes)
        for owner, (binds, closure) in candidate.items():
            require((binds, closure) == baseline[owner], f"{version} changed {owner}")
            missing = sum(not provider for _, _, _, provider in binds)
            print(f"{version} {owner} identical={len(binds)} weak_null={missing} closure={len(closure)}")


if __name__ == "__main__":
    main()
