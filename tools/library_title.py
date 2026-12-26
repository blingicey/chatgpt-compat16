"""Check Library label indices in memory. Do not report resource contents."""
import ctypes
import json
import lzma
from pathlib import Path
import sys


def unpack(path):
    raw = path.read_bytes()
    size = int.from_bytes(raw[:8], "little")
    if not 0 < size <= 8 * 1024 * 1024:
        raise ValueError("size")
    if path.suffix == ".lzma":
        data = lzma.decompress(raw[8:])
    else:
        decode = ctypes.CDLL("/usr/lib/libcompression.dylib").compression_decode_buffer
        decode.restype = ctypes.c_size_t
        decode.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p,
                           ctypes.c_size_t, ctypes.c_void_p, ctypes.c_int]
        out = ctypes.create_string_buffer(size + 1)
        n = decode(out, len(out), raw[8:], len(raw) - 8, None, 0x801)  # COMPRESSION_LZFSE
        data = out.raw[:n]
    if len(data) != size:
        raise ValueError("length")
    return json.loads(data)


def check(root):
    zh = unpack(root / "zh.json.lzma")
    keys = unpack(root / "SharedKeys/keys.json.lzfse")
    if isinstance(keys, dict):
        keys = sorted(keys, key=keys.get)
    if len(keys) != len(zh):
        raise ValueError("index")
    en = unpack(root / "en.json.lzfse")
    if len(en) != len(zh):
        raise ValueError("language")
    for index, label in enumerate(zh):
        if label == "资料库" or keys[index] == "file_library_title":
            print(f"index={index} zh={int(label == '资料库')} en={int(en[index] == 'Library')} "
                  f"file_title={int(keys[index] == 'file_library_title')} "
                  f"plain={int(keys[index] == 'Library')}")


if __name__ == "__main__":
    try:
        check(Path(sys.argv[1]))
    except (OSError, ValueError, IndexError, TypeError, KeyError, lzma.LZMAError):
        print("Library label check unavailable")
        sys.exit(1)
