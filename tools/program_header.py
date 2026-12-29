"""iOS 16 MH_EXECUTE budget, shared by patch_bin and device packaging."""
import struct
import sys

LIMIT = 16384
# Tools that sign a package again often add a library of their own, or several (56 to 100 bytes each). A program that no
# longer fits ends before anything of it runs, and iOS writes no crash report.
ROOM = 1024
MH_EXECUTE = 2
FRAMEWORKS = "/System/Library/Frameworks"
LOADS = (0xc, 0x8000001f)       # not the weak ones: iOS 16 may lack those, and another folder must not answer for them


def check_program(data):
    magic, cpu, _, kind, count, size = struct.unpack_from("<6I", data)
    if (magic, cpu, kind) != (0xfeedfacf, 0x0100000c, MH_EXECUTE):
        raise ValueError("Expected a thin arm64 MH_EXECUTE")
    end = 32 + size
    if end > LIMIT:
        raise ValueError(f"MH_EXECUTE header {end} bytes exceeds {LIMIT}")
    if not count or len(data) < end:
        raise ValueError("Missing or truncated load commands")
    off = 32
    for _ in range(count):
        if off + 8 > end:
            raise ValueError("Truncated load command")
        length = struct.unpack_from("<I", data, off + 4)[0]
        if length < 8 or length % 8 or off + length > end:
            raise ValueError("Invalid cmdsize")
        off += length
    if off != end:
        raise ValueError("ncmds does not cover sizeofcmds")
    return count, end


def make_room(data):
    """Name the system's frameworks by the program's own search path when less than ROOM is left. Returns how many.

    dyld finds the same file and the order of the libraries stays. The commands move together. tools/verify_package.py makes
    sure that the package holds no framework of the same name.
    """
    count, end = check_program(data)
    if end + ROOM <= LIMIT:
        return 0
    commands, off = [], 32
    for _ in range(count):
        kind, length = struct.unpack_from("<II", data, off)
        commands.append((kind, bytes(data[off:off + length])))
        off += length
    text = lambda raw: raw[struct.unpack_from("<I", raw, 8)[0]:].split(b"\0")[0].decode()
    if FRAMEWORKS not in [text(raw) for kind, raw in commands if kind == 0x8000001c]:
        raise ValueError(f"{end} bytes, and no search path for {FRAMEWORKS}")
    out, changed = bytearray(), 0
    for kind, raw in commands:
        if kind in LOADS and text(raw).startswith(FRAMEWORKS + "/"):
            name = ("@rpath" + text(raw)[len(FRAMEWORKS):]).encode() + b"\0"
            size = (24 + len(name) + 7) & ~7
            raw = (struct.pack("<III", kind, size, 24) + raw[12:24] + name).ljust(size, b"\0")
            if any(k in LOADS + (0x80000018,) and text(other) == name[:-1].decode() for k, other in commands):
                raise ValueError(f"The app has its own {name[:-1].decode()}")
            changed += 1
        out += raw
    data[32:end] = out.ljust(end - 32, b"\0")
    struct.pack_into("<I", data, 20, len(out))
    if check_program(data)[1] + ROOM > LIMIT:
        raise ValueError(f"MH_EXECUTE header leaves less than {ROOM} bytes for signing tools")
    return changed


def add_library(data, path):
    """What a signing tool does, for the simulator: one more library, here one that may be missing."""
    count, end = check_program(data)
    name = path.encode() + b"\0"
    size = (24 + len(name) + 7) & ~7
    if any(data[end:end + size]):
        raise ValueError("No room behind the commands")
    data[end:end + size] = (struct.pack("<6I", 0x80000018, size, 24, 2, 0x10000, 0x10000) + name).ljust(size, b"\0")
    struct.pack_into("<II", data, 16, count + 1, end + size - 32)
    return check_program(data)


if __name__ == "__main__":
    if sys.argv[2:3] == ["--add"]:
        with open(sys.argv[1], "r+b") as f:
            head = bytearray(f.read(2 * LIMIT))
            count, end = add_library(head, sys.argv[3])
            f.seek(0)
            f.write(head)
        print(f"MH_EXECUTE: {count} commands, {end}/{LIMIT} bytes")
        raise SystemExit
    with open(sys.argv[1], "rb") as f:
        count, end = check_program(f.read(LIMIT))
    # --signed: a package that was signed again may have used the room.
    if end + ROOM > LIMIT and sys.argv[2:] != ["--signed"]:
        raise SystemExit(f"MH_EXECUTE header {end} bytes leaves less than {ROOM} for signing tools")
    print(f"MH_EXECUTE: {count} commands, {end}/{LIMIT} bytes")
