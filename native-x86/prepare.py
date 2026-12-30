"""Materialize the pinned GPL SuperBLT x86 source and apply our patch."""
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
UPSTREAM = "https://gitlab.com/znixian/payday2-superblt.git"
REVISION = "2613797e833b983fb5f55b5d6fb075a0518fe55c"
PATCH = ROOT / "patches/universal-start.patch"

def git(*args, cwd=None, patch_bytes=None):
    subprocess.run(["git", "-c", "core.autocrlf=false", *map(str, args)],
                   cwd=cwd, check=True, input=patch_bytes)

def main():
    dest = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "_source"
    if dest.exists():
        raise SystemExit(f"Refusing to overwrite {dest}; use a fresh build directory")
    dest.mkdir(parents=True)
    git("init", cwd=dest)
    git("config", "core.autocrlf", "false", cwd=dest)
    git("remote", "add", "origin", UPSTREAM, cwd=dest)
    git("fetch", "--depth", "1", "origin", REVISION, cwd=dest)
    git("checkout", "--detach", REVISION, cwd=dest)
    git("submodule", "update", "--init", "--recursive", "--depth", "1", cwd=dest)
    patch_bytes = PATCH.read_bytes().replace(b"\r\n", b"\n")
    git("apply", "--check", "-", cwd=dest, patch_bytes=patch_bytes)
    git("apply", "-", cwd=dest, patch_bytes=patch_bytes)
    # Guarantee test and runtime classifier are the same implementation.
    detector = dest / "platforms/w32/signatures/profile_detector.hpp"
    assert detector.read_bytes().replace(b"\r\n", b"\n") == (ROOT/"tests/profile_detector.hpp").read_bytes().replace(b"\r\n", b"\n")
    cpu_detector = dest / "platforms/w32/signatures/cpu_topology_fix.hpp"
    assert cpu_detector.read_bytes().replace(b"\r\n", b"\n") == (ROOT/"tests/cpu_topology_fix.hpp").read_bytes().replace(b"\r\n", b"\n")
    print(f"Prepared {dest} from {REVISION}")

if __name__ == "__main__":
    main()
