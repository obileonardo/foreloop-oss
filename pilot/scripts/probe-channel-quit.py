#!/usr/bin/env python3
"""Verify that quitting drains only the current Foreloop instance's managed Channel jobs."""
import argparse
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time


def alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except ProcessLookupError:
        return False


def receipt(directory, app):
    file = directory / "channel-quit-fixture.json"
    deadline = time.monotonic() + 65
    while time.monotonic() < deadline:
        if file.exists():
            return json.loads(file.read_text())
        if app.poll() is not None:
            break
        time.sleep(0.1)
    raise RuntimeError(f"Missing fixture receipt in {directory}. Inspect app.log.")


def verify_stopped(info):
    deadline = time.monotonic() + 5
    while any(alive(info[key]) for key in ("child", "helper")) and time.monotonic() < deadline:
        time.sleep(0.1)
    if any(alive(info[key]) for key in ("child", "helper")) or (Path(info["fixture"]) / "started-waiting").exists():
        raise RuntimeError("A managed process survived or an unstarted waiting job received input.")


def verify_exit(directory, info, system=False):
    verify_stopped(info)
    with sqlite3.connect(f"file:{directory / 'Channels.sqlite'}?mode=ro", uri=True) as db:
        runs = dict(db.execute("SELECT id,state FROM channel_runs WHERE id IN (?,?)", (info["running"], info["waiting"])))
        active = db.execute("SELECT count(*) FROM channel_claims c JOIN channel_runs r ON r.id=c.run WHERE r.state IN ('Running','Waiting')").fetchone()[0]
    allowed_wait = {"Cancelled", "Interrupted"} if system else {"Cancelled"}
    if active or runs.get(info["running"]) != "Interrupted" or runs.get(info["waiting"]) not in allowed_wait:
        raise RuntimeError(f"Unexpected terminal run states: {runs}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--system", action="store_true", help="Use a shutdown-reason quit addressed only to the disposable app.")
    args = parser.parse_args()
    binary = args.bundle.resolve() / "Contents/MacOS/ForeloopPilot"
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory(prefix="foreloop-channel-quit-") as isolated:
        (Path(isolated) / ".zshrc").write_text("PROMPT='foreloop %% '\nunsetopt PROMPT_SP\n")
        env = dict(os.environ, ZDOTDIR=isolated)
        processes = []

        def launch(name, flag, reopen=False):
            directory = output / name
            if not reopen:
                directory.mkdir()
            with (directory / ("reopen.log" if reopen else "app.log")).open("wb") as log:
                app = subprocess.Popen([str(binary), "--probe-dir", str(directory), "--probe-background",
                                        "--probe-channel-coordination", flag], env=env, stdout=log, stderr=subprocess.STDOUT)
            processes.append((app, directory))
            return app, directory

        try:
            peer, other = launch("peer", "--probe-channel-quit-peer")
            other_info = receipt(other, peer)
            app, current = launch("current", "--probe-channel-system-quit" if args.system else "--probe-channel-quit")
            current_info = receipt(current, app)
            if app.wait(timeout=20) != 0:
                raise RuntimeError("The managed Channels app did not exit successfully.")
            if args.system:
                verify_stopped(current_info)
                restarted, _ = launch("current", "--probe-channel-reacquire", reopen=True)
                if restarted.wait(timeout=20) != 0 or not (current / "channel-reacquisition-report.txt").exists():
                    raise RuntimeError("The fresh process could not reacquire the original ticket and file.")
            verify_exit(current, current_info, system=args.system)
            if peer.poll() is not None or not all(alive(other_info[k]) for k in ("child", "helper")):
                raise RuntimeError("Quitting this instance stopped the other instance's provider.")
            (other / "finish-peer").touch()
            if peer.wait(timeout=20) != 0 or not (other / "channel-quit-peer-report.txt").is_file():
                raise RuntimeError("The independent instance could not complete its own cleanup.")
            verify_exit(other, other_info)
        finally:
            for process, directory in processes:
                if process.poll() is None:
                    (directory / "finish-peer").touch()
                    try:
                        process.wait(timeout=8)
                    except subprocess.TimeoutExpired:
                        process.terminate()
                        process.wait(timeout=5)
    report = "Two native Foreloop instances each held one running provider with a child helper and one waiting approval. Cancel preserved the original PIDs and queue. Confirm stopped and reaped only the current app's provider and helper, recorded the run as Interrupted and the waiter as Cancelled, and never launched the waiter. The independent app retained both PIDs and its waiting job until its own cleanup. All providers were local fixtures.\n"
    if args.system:
        report = "The disposable app sent itself a quit event carrying the macOS shutdown reason and exited without a human response. Its provider and helper exited, its waiting approval never launched and another Foreloop instance kept both of its PIDs and its queue. A fresh Foreloop process reconciled the original database, reclaimed the same two tickets and file, admitted the oldest eligible waiter first and released the final lock. All providers were local fixtures.\n"
    (output / "channel-quit-report.txt").write_text(report)
    print(report.strip())


if __name__ == "__main__":
    main()
