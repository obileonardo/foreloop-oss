#!/usr/bin/env python3
"""Run the native quit/reopen matrix in disposable workspaces. Usage: script APP_BUNDLE NEW_PROOF_DIR."""

import argparse
import json
import os
import signal
from pathlib import Path
import struct
import subprocess
import tempfile
import time


LAYOUTS = ("workstation", "silo", "roadster", "severance")
LOOKS = ("midnightGlass", "paperStudio")
AGENTS = ("codex", "gemini")
RESUME_ARGUMENTS = {"codex": ["resume", "--last"], "gemini": ["--resume", "latest"]}
FIXTURE = '''#!/bin/sh
set -eu
marker="$FORELOOP_QUIT_PROOF/$FORELOOP_SPACE.$FORELOOP_QUIT_PHASE"
printf '%s\\n' "$$" > "$marker.started"
printf '%s\\n' "$$" >> "$marker.pids"
printf '%s\\n' "$@" >> "$marker.all-arguments"
printf '%s\\n' "$@" > "$marker.arguments"
/bin/pwd -P > "$marker.directory"
while IFS= read -r line; do
    if [ "$line" = fixture-exit ]; then exit 0; fi
    if [ "$line" = checkpoint ]; then
        printf '%s\\n' "$$" > "$marker.alive"
    fi
done
'''


def run_phase(executable, phase, layout, look, evidence, project, zdot):
    providers = project.parent / "bin"
    env = dict(os.environ, PATH=f"{providers}:/usr/bin:/bin:/usr/sbin", ZDOTDIR=str(zdot), SHELL="/bin/zsh",
               FORELOOP_QUIT_PROOF=str(evidence), FORELOOP_QUIT_PHASE=phase)
    command = [str(executable), "--probe-dir", str(evidence), "--probe-quit-recovery", phase, layout, look]
    with (evidence / f"{phase}.log").open("wb") as log:
        if phase not in ("interrupt", "recover"):
            result = subprocess.run(command, env=env, cwd=project, stdout=log, stderr=subprocess.STDOUT, timeout=45)
        else:
            with subprocess.Popen(command, env=env, cwd=project, stdout=log, stderr=subprocess.STDOUT) as result:
                try:
                    deadline = time.monotonic() + 45
                    while result.poll() is None and time.monotonic() < deadline:
                        if phase == "interrupt" and (evidence / "ready.txt").is_file():
                            if len((evidence / "codex.interrupt.pids").read_text().splitlines()) == 2:
                                result.kill()
                                if result.wait(timeout=5) != -signal.SIGKILL:
                                    raise RuntimeError("Test process did not exit by SIGKILL")
                                return
                        if phase == "recover" and (evidence / "retry.txt").exists() and (project / "Offline").exists():
                            (project / "Offline").rename(project / "Agents")
                            (evidence / "available.txt").write_text("Ready")
                        time.sleep(0.05)
                    result.wait(timeout=1)
                finally:
                    if result.poll() is None:
                        result.kill()
    if phase == "interrupt":
        raise RuntimeError(f"Test app exited before interruption. See {evidence / 'interrupt.log'}")
    if result.returncode:
        raise RuntimeError(f"{layout} {look} {phase} exited {result.returncode}. See {evidence / (phase + '.log')}")
    expected = {"active": "active-confirmed.txt", "reopen": "reopen-verified.txt", "idle": "idle-requested.txt",
                "recover": "recovered.txt", "clean": "clean.txt",
                "busy": "busy-verified.txt", "window-close": "edge-window-close.txt", "ended": "edge-ended.txt", "system-quit": "edge-system-quit.txt"}[phase]
    if phase in ("active", "system-quit"):
        sessions = json.loads((evidence / "QuitRecovery.json").read_text())["sessions"]
        if not sessions or any(entry.get("interrupted") for entry in sessions):
            raise RuntimeError(f"{phase} failed to commit a clean quit notice")
    if not (evidence / expected).is_file():
        raise RuntimeError(f"{layout} {look} {phase} exited before {expected}")


def verify_children_exited(evidence, phase):
    pids = {name: int((evidence / f"{name}.{phase}.started").read_text()) for name in AGENTS}
    if len(set(pids.values())) != len(AGENTS):
        raise RuntimeError("The agents did not start independent fixture processes")
    for name, pid in pids.items():
        if phase == "active" and int((evidence / f"{name}.active.alive").read_text()) != pid:
            raise RuntimeError(f"{name} was replaced on Cancel")
        if phase == "reopen":
            if ((evidence / f"{name}.reopen.directory").read_text() !=
                    (evidence / f"{name}.active.directory").read_text()):
                raise RuntimeError(f"{name} restarted in the wrong directory")
            if (evidence / f"{name}.reopen.arguments").read_text().splitlines()[-2:] != RESUME_ARGUMENTS[name]:
                raise RuntimeError(f"{name} did not receive its session continuation arguments")
        deadline = time.monotonic() + 5
        while True:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                break
            if time.monotonic() >= deadline:
                raise RuntimeError(f"The {name} fixture process survived Quit")
            time.sleep(0.05)


def verify_capture(path, compact=False):
    with path.open("rb") as png:
        header = png.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise RuntimeError(f"Invalid screenshot: {path}")
    width, height = struct.unpack(">II", header[16:24])
    sizes = ((1024, 680), (2048, 1360)) if compact else ((1440, 900), (2880, 1800))
    if (width, height) not in sizes:
        raise RuntimeError(f"Unexpected whole-window dimensions {width}x{height}: {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--layout", choices=LAYOUTS, help="Run one layout for a focused regression check")
    parser.add_argument("--crash-only", action="store_true", help="Only exercise the forced interruption matrix")
    args = parser.parse_args()
    executable = args.app.resolve() / "Contents/MacOS/ForeloopPilot"
    if not os.access(executable, os.X_OK):
        parser.error(f"Missing Foreloop app executable at {executable}")
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    report = []
    with tempfile.TemporaryDirectory(prefix="foreloop-quit-") as root:
        project = Path(root).resolve() / "Project"
        (project / "Sources").mkdir(parents=True)
        (project / "PROJECT.md").write_text("# Foreloop quit recovery fixture\n")
        providers = project.parent / "bin"
        providers.mkdir()
        for name in AGENTS:
            fixture = providers / name
            fixture.write_text(FIXTURE)
            fixture.chmod(0o700)
        zdot = project.parent / "zdot"
        zdot.mkdir()
        (zdot / ".zshrc").write_text("unsetopt sharehistory\nHISTFILE=/dev/null\nPROMPT='%1~ %# '\n")
        (project / "Agents").mkdir()
        (project / "Sources" / "check.txt").write_text("Focus restored\nFIXTURE_TOKEN=private-fixture\n")
        crash_zdot = project.parent / "crash-zdot"
        crash_zdot.mkdir()
        (crash_zdot / ".zshrc").write_text("unsetopt sharehistory\nHISTFILE=/dev/null\nPROMPT='FIXTURE_READY> '\n")
        for look in LOOKS:
            evidence = output / f"crash-{look}"
            evidence.mkdir()
            layout = args.layout or "workstation"
            run_phase(executable, "interrupt", layout, look, evidence, project, crash_zdot)
            retained = evidence / "ShellRecoveryOutput.json"
            restart = look == "paperStudio"
            if retained.exists() != restart:
                raise RuntimeError("Unexpected output retention")
            for saved in evidence.glob("*.json"):
                if any(value in saved.read_text() for value in ["private-fixture", "unsent-draft"]):
                    raise RuntimeError(f"Private marker in {saved.name}")
            if restart:
                (project / "Agents").rename(project / "Offline")
            else:
                (project / "Sources").rename(project / "OfflineSources")
            run_phase(executable, "recover", layout, look, evidence, project, crash_zdot)
            if not restart:
                (project / "OfflineSources").rename(project / "Sources")
            if retained.exists() or (evidence / "QuitRecovery.json").exists():
                raise RuntimeError("Stale output or restart notice after recovery")
            if restart:
                if len(set((evidence / "codex.recover.pids").read_text().splitlines())) != 2:
                    raise RuntimeError("Expected two independent restarted processes")
                if "--last" in (evidence / "codex.recover.all-arguments").read_text():
                    raise RuntimeError("Two agents sharing a folder resumed the same conversation")
                if (evidence / "codex.recover.directory").read_text().strip() != str(project / "Agents"):
                    raise RuntimeError("Wrong folder after Retry")
            elif any(evidence.glob("*.recover.started")):
                raise RuntimeError("An agent started after Dismiss")
            run_phase(executable, "clean", layout, look, evidence, project, crash_zdot)
            if (evidence / "ShellWorkspace.json").exists():
                raise RuntimeError("Opting out left a workspace behind")
            for name in ("interrupted", "activity"):
                verify_capture(evidence / f"{name}.png")
                verify_capture(evidence / f"{name}-compact.png", compact=True)
            action = "Missing folder, Retry, split restart, redacted output and revocation" if restart else "Dismiss, offline Shell tab recovery, default privacy"
            report.append(f"{layout}, {look}: SIGKILL, Shell restoration, {action} and clean launch passed.")
            print(report[-1], flush=True)
        layouts = [args.layout] if args.layout else LAYOUTS
        for layout in ([] if args.crash_only else layouts):
            for look in LOOKS:
                evidence = output / f"{layout}-{look}"
                evidence.mkdir()
                run_phase(executable, "active", layout, look, evidence, project, zdot)
                verify_children_exited(evidence, "active")
                run_phase(executable, "reopen", layout, look, evidence, project, zdot)
                if look == "paperStudio":
                    verify_children_exited(evidence, "reopen")
                elif any(evidence.glob("*.reopen.started")):
                    raise RuntimeError("Dismissing the reopen notice restarted an agent")
                for screenshot in ("quit.png", "reopen.png"):
                    verify_capture(evidence / screenshot)
                choice = ("Explicit restart launched two new fixture processes in their saved folders. Disabling the quit question allowed both to exit."
                          if look == "paperStudio" else "Dismissing the notice kept both agents stopped.")
                report.append(f"{layout}, {look}: Cancel retained both agent PIDs. Quit ended both. Reopen restored the Shell tabs, split and working directory. {choice} Both windows captured.")
                print(report[-1], flush=True)
            idle = output / f"{layout}-idle"
            idle.mkdir()
            run_phase(executable, "idle", layout, LOOKS[0], idle, project, zdot)
            report.append(f"{layout}: Command-Q exited with only an idle Shell and no confirmation interaction.")
            print(report[-1], flush=True)
            if layout == "workstation":
                busy = output / "workstation-busy-shell"
                busy.mkdir()
                run_phase(executable, "busy", layout, LOOKS[0], busy, project, zdot)
                report.append("The running Shell foreground job was named. Escape kept it alive. Control-C cleared the job and Command-Q exited normally.")
                print(report[-1], flush=True)
                for phase in ("window-close", "ended", "system-quit"):
                    edge = output / ("workstation-" + phase)
                    edge.mkdir()
                    run_phase(executable, phase, layout, LOOKS[0], edge, project, zdot)
                    if phase == "ended" and (edge / "QuitRecovery.json").exists():
                        raise RuntimeError("A finished fixture session wrote a reopen notice")
                    if phase == "system-quit" and not (edge / "QuitRecovery.json").is_file():
                        raise RuntimeError("The restart-reason quit lost its agent recovery notice")
                    report.append((edge / ("edge-" + phase + ".txt")).read_text().strip())
                    print(report[-1], flush=True)
    (output / "quit-recovery-report.txt").write_text("\n".join(report) + "\n")


if __name__ == "__main__":
    main()
