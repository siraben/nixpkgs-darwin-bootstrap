"""Time individual derivations while a Nix stage builds its prerequisites."""

import json
import subprocess
import sys
import time
from datetime import datetime


def timestamp():
    return datetime.now().astimezone().isoformat(timespec="milliseconds")


def record(lines, report, verbose):
    # A Nix activity ends even if its build failed. The stage's exit code
    # tells us whether to use the result. Match by ID because jobs overlap.
    running = {}
    print("started\tended\telapsed_seconds\tderivation", file=report)
    for line in lines:
        if not line.startswith("@nix "):
            sys.stderr.write(line)
            continue
        event = json.loads(line[5:])
        action = event["action"]
        if action == "start" and event["type"] == 105:  # actBuild
            drv = event["fields"][0]
            running[event["id"]] = (time.monotonic(), timestamp(), drv)
            print(f"building {drv}", file=sys.stderr)
        elif action == "stop" and event["id"] in running:
            start, wall, drv = running.pop(event["id"])
            elapsed = time.monotonic() - start
            print(wall, timestamp(), f"{elapsed:.6f}", drv, sep="\t", file=report, flush=True)
        elif action == "msg" and event["level"] <= 3:
            print(event["msg"], file=sys.stderr)
        elif verbose and action == "result" and event["type"] in (101, 107):
            print(event["fields"][0], file=sys.stderr)


if __name__ == "__main__":
    path, *command = sys.argv[1:]
    with open(path, "x", encoding="utf-8") as report:
        with subprocess.Popen(
            [*command, "--log-format", "internal-json"],
            stderr=subprocess.PIPE,
            text=True,
            errors="replace",
        ) as build:
            record(build.stderr, report, "--print-build-logs" in command)
        sys.exit(build.returncode)
