#!/usr/bin/env python3
"""Rank Nix builds by the time each was the only job in the supplied logs."""

import argparse
import csv
import math
import sys
from datetime import datetime
from pathlib import Path


def read_jobs(path):
    with path.open(newline="", encoding="utf-8") as stream:
        rows = csv.DictReader(stream, delimiter="\t")
        if not {"started", "elapsed_seconds", "derivation"}.issubset(rows.fieldnames or []):
            raise ValueError(f"{path} is missing build timings")
        for row in rows:
            if not row["derivation"]:
                raise ValueError(f"{path}:{rows.line_num} is missing a derivation")
            start = datetime.fromisoformat(row["started"])
            seconds = float(row["elapsed_seconds"])
            if start.tzinfo is None or not math.isfinite(seconds) or seconds < 0:
                raise ValueError(f"{path}:{rows.line_num} has an invalid time")
            yield start.timestamp(), seconds, row["derivation"]


def measure(jobs):
    # Between consecutive starts and stops the same jobs are running.
    # Count this interval once, and attribute it only if one job ran alone.
    events = []
    for index, (start, seconds, _) in enumerate(jobs):
        events.append((start, index))
        events.append((start + seconds, index))

    running = set()
    alone = [0.0] * len(jobs)
    busy = previous = 0.0
    for now, index in sorted(events):
        if running:
            busy += now - previous
            if len(running) == 1:
                (only,) = running
                alone[only] += now - previous
        # Each job appears twice, first at its start and then at its end.
        if index in running:
            running.remove(index)
        else:
            running.add(index)
        previous = now
    return busy, alone


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path, help="*.log.builds.tsv from one timing run")
    args = parser.parse_args()
    try:
        jobs = [job for path in args.logs for job in read_jobs(path)]
    except (OSError, ValueError, TypeError) as error:
        parser.error(str(error))
    busy, alone = measure(jobs)
    print(f"{len(jobs)} jobs, {busy:.3f} s with at least one job running", file=sys.stderr)
    print("alone_seconds\telapsed_seconds\tderivation")
    for seconds, (_, elapsed, drv) in sorted(zip(alone, jobs), reverse=True):
        print(f"{seconds:.3f}\t{elapsed:.3f}\t{Path(drv).name}")


if __name__ == "__main__":
    main()
