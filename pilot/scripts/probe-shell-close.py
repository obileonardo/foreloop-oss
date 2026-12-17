"""Exercise the shell transition in an isolated Foreloop Test bundle."""
import argparse
import json
from pathlib import Path
import os
import plistlib
import subprocess
import tempfile
import uuid


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--capture-output", action="store_true")
    parser.add_argument("--stress", action="store_true", help="Repeat 24 immediate idle closes, half beside a job")
    options = parser.parse_args()
    contents = options.bundle.resolve() / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    if info.get("ForeloopBuildVariant") != "test" or info.get("CFBundleIdentifier") != "com.elvisobi.foreloop.pilot.test":
        parser.error("Use an isolated Foreloop Test bundle.")

    build = Path(__file__).resolve().parents[1] / "build"
    build.mkdir(exist_ok=True)
    directory = Path(tempfile.mkdtemp(dir=build, prefix="shell-close-"))
    # Keep the shell visible to the process census just before exec. The
    # command is local and the delay only affects the fixture's Vim launch.
    (directory / ".zshrc").write_text("""autoload -Uz add-zsh-hook
function fixture_slow_exec() {
    if [[ "$1" == *"/usr/bin/vim"* ]]; then
        /bin/zsh -fc 'zmodload zsh/zselect; zselect -t 6'
    fi
}
add-zsh-hook preexec fixture_slow_exec
""")
    if options.capture_output:
        settings = dict(copyOnSelect=True, profiles=[], captureCommandOutput=True)
        (directory / "Terminal.json").write_text(json.dumps(settings))

    # The same native probe also verifies that a malformed agent survives
    # editing a valid neighbour. Supply both without touching real profiles.
    profiles = [
        dict(id=str(uuid.uuid4()), name=name, contextFiles=files, avatar="terminal",
             instructions="Review keyboard navigation.", platformID="codex", model="review-2", role="Review",
             permissions=dict(commit=False, computerUse=False, network=False, push=False,
                              shell=False, writeFolders=[]))
        for name, files in [("Rowan", 7), ("Sage", [])]
    ]
    (directory / "Agents.json").write_text(json.dumps(dict(profiles=profiles)))
    print(directory, flush=True)
    subprocess.run([contents / "MacOS/ForeloopPilot", "--probe-dir", directory,
                    "--probe-background", "--probe-keeping-work"] + (["--probe-stress-close"] if options.stress else []),
                   env=dict(os.environ, SHELL="/bin/zsh", ZDOTDIR=str(directory)), check=True, timeout=180)
    print((directory / "keeping-work.txt").read_text())


if __name__ == "__main__":
    main()
