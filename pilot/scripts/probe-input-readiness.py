"""Measure process launch to focused zsh and AppKit key events to echoed cells in Foreloop Test."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
binary = args.app.resolve() / "Contents/MacOS/ForeloopPilot"
proof = args.output.resolve()
proof.mkdir(parents=True, exist_ok=False)
with tempfile.TemporaryDirectory(prefix="foreloop-input-") as base:
    work = Path(base).resolve()
    (work / ".zshrc").write_text("unsetopt sharehistory\nHISTFILE=/dev/null\nPROMPT='FORELOOP_READY>'\n")
    env = dict(os.environ, PATH="/usr/bin:/bin:/usr/sbin", ZDOTDIR=str(work), SHELL="/bin/zsh")
    with (proof / "probe.log").open("wb") as log:
        marker = proof / "prompt-ready"
        # One monotonic clock includes process creation and discovery of the ready marker.
        start = time.monotonic()
        with subprocess.Popen([str(binary), "--probe-dir", str(proof), "--probe-input-readiness"],
                              env=env, cwd=work, stdout=log, stderr=subprocess.STDOUT) as app:
            try:
                while not marker.exists():
                    if app.poll() is not None or time.monotonic() - start > 15:
                        raise RuntimeError("No focused prompt. Check probe.log.")
                    time.sleep(0.001)
                elapsed = 1000 * (time.monotonic() - start)
                if app.wait(timeout=20):
                    raise RuntimeError("Echo probe failed. Check probe.log.")
            finally:
                if app.poll() is None:
                    app.kill()
        result = f"Launch to focused prompt, including marker polling, {elapsed:.2f} ms."
        (proof / "launch.txt").write_text(result + "\n")
        print(result)
print((proof / "responsiveness.txt").read_text().strip())
