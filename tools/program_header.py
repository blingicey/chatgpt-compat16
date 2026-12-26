"""iOS 16 MH_EXECUTE budget, shared by patch_bin and device packaging."""
import struct
import sys

LIMIT = 16384
MH_EXECUTE = 2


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


if __name__ == "__main__":
    with open(sys.argv[1], "rb") as f:
        count, end = check_program(f.read(LIMIT))
    print(f"MH_EXECUTE: {count} commands, {end}/{LIMIT} bytes")
