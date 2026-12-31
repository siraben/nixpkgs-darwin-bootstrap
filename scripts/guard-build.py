#!/usr/bin/env python3
"""Watch taskgated during one local build, outside the bootstrap graph.

A previous Mac panicked in the Mach voucher allocator while taskgated was
looking up detached signatures. The unified log exposes these lookups for
the whole host. It cannot tell us how many vouchers remain. The limits
come from the previous review. A low count cannot guarantee safety.
"""

import argparse
import heapq
import json
import os
import queue
import signal
import subprocess
import sys
import threading
import time
from datetime import datetime

FILTER = (
    "--style",
    "ndjson",
    "--predicate",
    'process == "taskgated" AND eventMessage CONTAINS "DetachedSignatures"',
)


class Lookups:
    """Seed the rolling minute from the log, then count each live event once."""

    def __init__(self):
        self.recent = []
        self.total = 0
        self.peak = 0
        self.history = set()

    def record(self, event, *, historical=False):
        if event.get("eventType") != "logEvent":
            raise RuntimeError("unexpected taskgated log event")
        key = event["machTimestamp"]
        if historical:
            self.history.add(key)
        elif key in self.history:
            # The stream was already open during the initial log query.
            return
        else:
            self.total += 1
        when = datetime.strptime(event["timestamp"], "%Y-%m-%d %H:%M:%S.%f%z")
        # The query and the live stream can deliver events out of order.
        heapq.heappush(self.recent, when.timestamp())

    def sample(self, now):
        while self.recent and self.recent[0] <= now - 60:
            heapq.heappop(self.recent)
        self.peak = max(self.peak, len(self.recent))
        return len(self.recent)


def read_events(stream, events):
    try:
        for line in stream:
            if not line.startswith("Filtering the log data"):
                events.put(json.loads(line))
    except (OSError, ValueError) as error:
        events.put(error)
    finally:
        events.put(None)


def stop_group(process):
    # Signal just the command we started, including Make's descendants.
    try:
        os.killpg(process.pid, signal.SIGTERM)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            process.poll()
            os.killpg(process.pid, 0)
            time.sleep(0.05)
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    except PermissionError:
        # Darwin may deny a group probe while Nix is still shutting down.
        # Allow the client to finish cancellation and preserve exit 86.
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            raise
        return
    process.wait()


def receive(events, counts, *, timeout):
    try:
        event = events.get(timeout=timeout)
    except queue.Empty:
        return
    if event is None:
        raise RuntimeError("taskgated log stream ended")
    if isinstance(event, Exception):
        raise event
    counts.record(event)


def watch(args, events, report):
    counts = Lookups()
    history = subprocess.check_output(
        ["/usr/bin/log", "show", *FILTER, "--info", "--last", "60s"],
        text=True,
        timeout=30,
    )
    snapshot = [json.loads(line) for line in history.splitlines()]
    if not snapshot or not snapshot[-1].get("finished"):
        raise RuntimeError("incomplete taskgated log query")
    for event in snapshot[:-1]:
        counts.record(event, historical=True)

    # Catch an unavailable log stream before starting a new workload.
    while not events.empty():
        receive(events, counts, timeout=0)

    print("timestamp\tlast_minute\tpeak_minute\tduring_build\taction", file=report)
    next_report = 0
    build = None
    try:
        while True:
            now = time.time()
            rate = counts.sample(now)
            action = "continue"
            if rate >= args.per_minute or counts.total >= args.total:
                action = "stop"
            # Account for a burst already queued when the command exits.
            elif build and build.poll() is not None and events.empty():
                action = "finished"
            if action != "continue" or now >= next_report:
                stamp = datetime.now().astimezone().isoformat(timespec="seconds")
                print(
                    stamp,
                    rate,
                    counts.peak,
                    counts.total,
                    action,
                    sep="\t",
                    file=report,
                    flush=True,
                )
                next_report = now + 20
            if action == "stop":
                print(
                    f"taskgated guard stopped the build at {rate} lookups "
                    f"in one minute, {counts.total} since launch",
                    file=sys.stderr,
                )
                return 86
            if action == "finished":
                return build.returncode if build.returncode >= 0 else 128 - build.returncode
            if build is None:
                build = subprocess.Popen(args.command, start_new_session=True)
            receive(events, counts, timeout=0.25)
    finally:
        if build and build.poll() is None:
            stop_group(build)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--per-minute", type=int, default=500)
    parser.add_argument("--total", type=int, default=25000)
    parser.add_argument("--report", required=True, help="new TSV file")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.command[:1] == ["--"]:
        args.command.pop(0)
    if not args.command or min(args.per_minute, args.total) < 1:
        parser.error("supply a command and positive limits")

    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, lambda number, frame: sys.exit(128 + number))

    # A timing harness can recognize its supervisor after re-exec.
    os.environ["DARWIN_BUILD_GUARD_PID"] = str(os.getpid())
    with open(args.report, "x", encoding="utf-8") as report:
        events = queue.Queue()
        with subprocess.Popen(
            ["/usr/bin/log", "stream", *FILTER, "--level", "info"],
            stdout=subprocess.PIPE,
            text=True,
        ) as stream:
            try:
                reader = threading.Thread(
                    target=read_events, args=(stream.stdout, events), daemon=True
                )
                reader.start()
                return watch(args, events, report)
            finally:
                stream.terminate()
                reader.join(timeout=5)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except (
        OSError,
        RuntimeError,
        ValueError,
        KeyError,
        subprocess.SubprocessError,
    ) as error:
        sys.exit(f"build guard failed: {error}")
