"""Verify the actual device library and patched files before creating an IPA staging directory."""
import argparse
from pathlib import Path
import subprocess
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gpt import check_exports
from tools import app_profile, os16_floor as floor


# On early iOS 16 a missing URL part can trap in the system implementation.
# Keep this list independent of the patch tables: a deleted row there is
# precisely what this preflight needs to catch.
KEYCHAIN = {f"_SecItem{call}": f"_cc16_kc{call}" for call in ("Add", "CopyMatching", "Delete", "Update")}
URL_GETTERS = frozenset(
    f"_$s10Foundation3URLV{len(name)}{name}14percentEncoded{result}Sb_tF"
    for name, result in (("host", "SSSg"), ("path", "SS"), ("user", "SSSg"),
                         ("password", "SSSg"), ("query", "SSSg"), ("fragment", "SSSg"))
)
CGF = floor.APP + "Frameworks/ChatGPT.framework/ChatGPT"


def check_bindings(main, images):
    # Match each two-level bind using the app's rpaths, never the union of exports.
    libraries = {"@rpath/" + lib for lib in floor.LIBS}
    for lib in floor.LIBS:
        image = images[floor.APP + "Frameworks/" + lib]
        if image.get("build_platform") != 2:  # PLATFORM_IOS
            raise ValueError(f"Expected an iOS device library: {lib}")
    compat_path = floor.APP + "Frameworks/" + floor.LIBS[0]
    compat = images[compat_path]
    if compat.get("absolute", {}).get("__swiftImmortalRefCount") != 0x80000004ffffffff:
        raise ValueError("Expected the absolute Swift array header value for __swiftImmortalRefCount")
    allow_null = floor.NULL_DEFAULTS | {row["symbol"] for row in check_exports.inventory()
                                        if check_exports.scope(row).startswith("null-")}
    namespace = floor.Namespace(main, images, [])
    count = 0
    cgf_getters = set()
    keychain = {"direct": set(), "ours": set()}
    # tools/program_header.py may name a system framework by the search path, where the package's own come first.
    for owner, image in images.items():
        for name in image.get("searched", ()):
            if floor.APP + "Frameworks/" + name in images:
                raise ValueError(f"{owner}: the system's {name} has the name of one in the package")
    for need in floor.requirements(images):
        # Check every importer before filtering out system and weak imports.
        if need.symbol in URL_GETTERS:
            if (need.strength != "S" or need.library != "@rpath/" + floor.LIBS[0]
                    or namespace.bind(need) != compat_path):
                raise ValueError(f"{need.owner}: {need.symbol} must bind strongly to {floor.LIBS[0]}, "
                                 f"got {need.strength} {need.library}")
            if need.owner == CGF:
                cgf_getters.add(need.symbol)
        if need.symbol in KEYCHAIN and any(lib == "@rpath/" + floor.LIBS[0] for lib, _ in images[need.owner]["loads"]):
            keychain["direct"].add(f"{need.owner} {need.symbol}")
        keychain["ours"].update([need.symbol] if need.symbol.startswith("_cc16_kc") else [])
        if need.library not in libraries:
            continue
        # ActivityKit availability makes Swift emit weak imports even for
        # our own bridge. All seven entry points must ship together.
        bridge = need.library == "@rpath/libswiftSynchronization.dylib" and need.symbol.startswith("_cc16_activity_")
        if need.strength == "W" and not bridge:
            # Data imports can become weak in the patch. Keep checking those that were strong.
            if ((need.library, need.symbol) not in images[need.owner].get("downgraded", ())
                    or need.symbol in allow_null):
                continue
        if not namespace.bind(need):
            raise ValueError(f"{need.owner}: unresolved {need.library} {need.symbol}")
        count += bool(need.symbol)
    if CGF in images and cgf_getters != URL_GETTERS:
        raise ValueError(f"{CGF}: missing URL getter imports: {sorted(URL_GETTERS - cgf_getters)}")
    # The names have the same length: a deletion bound to the change, say, would go unnoticed everywhere else.
    for owner, image in images.items():
        for was, strength, library, now in image.get("renamed", ()):
            if (was in KEYCHAIN or now in KEYCHAIN.values()) and (now, strength, library) != (KEYCHAIN.get(was), "S", "@rpath/" + floor.LIBS[0]):
                raise ValueError(f"{owner}: {was} became {strength} {library} {now}")
    # One item must not be written through our entry and read past it.
    if keychain["ours"] and keychain["direct"]:
        raise ValueError(f"Keychain calls that bypass {floor.LIBS[0]}: {sorted(keychain['direct'])}")
    return count


def verify(config, bundle, patched, compat):
    if not compat.is_dir():
        raise ValueError("Expected the directory containing the three device libraries")
    work = app_profile.ROOT / ".ci/local"
    work.mkdir(parents=True, exist_ok=True)
    images = floor.inputs(config, bundle, compat, work, patched_dir=patched)
    return check_bindings(floor.APP + config["EXE"], images)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True)
    for arg in ("bundle", "patched", "compat"):
        parser.add_argument("--" + arg, type=Path, required=True)
    args = parser.parse_args()
    try:
        checked = verify(app_profile.profile(args.app), args.bundle, args.patched, args.compat)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))
    print(f"{args.app}: patched binaries match this profile and source, {checked} required compatibility binds resolved")
