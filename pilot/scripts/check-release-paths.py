"""Remove unused Xcode toolchain search paths from a release copy before signing."""
from pathlib import Path
import re
import subprocess
import sys


def load_paths(binary):
    commands = subprocess.check_output(["otool", "-l", binary], text=True)
    return set(re.findall(r"cmd LC_RPATH\s+cmdsize \d+\s+path (.+?) \(offset \d+\)", commands))


def clean(binary):
    paths = load_paths(binary)
    toolchains = [path for path in paths if path.startswith("/") and ".xctoolchain/" in path]
    if toolchains:
        linked = subprocess.check_output(["otool", "-L", binary], text=True)
        if "@rpath/" in linked:
            sys.exit("Review runtime dependencies before removing toolchain paths.")
        for path in toolchains:
            subprocess.run(["install_name_tool", "-delete_rpath", path, binary], check=True)
    if any(path.startswith("/") and not path.startswith(("/usr/lib/", "/System/Library/"))
           for path in load_paths(binary)):
        sys.exit("Unexpected absolute runtime search path in the release executable.")
    data = binary.read_bytes()
    if b"/Volumes/" in data or b"/Users/" in data:
        sys.exit("The release executable contains a local path.")


if __name__ == "__main__":
    clean(Path(sys.argv[1]))
