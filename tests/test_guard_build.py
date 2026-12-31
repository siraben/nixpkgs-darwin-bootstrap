"""Use synthetic events so the guard tests never execute unsigned tools."""

import io
import json
import queue
import runpy
import subprocess
import time
import unittest
from datetime import UTC, datetime
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

GUARD = runpy.run_path(str(Path(__file__).parents[1] / "scripts/guard-build.py"))


def lookup(second):
    when = datetime.fromtimestamp(second, UTC)
    return {
        "eventType": "logEvent",
        "timestamp": when.strftime("%Y-%m-%d %H:%M:%S.%f%z"),
        "machTimestamp": second,
    }


class GuardTests(unittest.TestCase):
    def test_overlap_and_expiry(self):
        counts = GUARD["Lookups"]()
        counts.record(lookup(101), historical=True)
        counts.record(lookup(101))
        counts.record(lookup(100))
        self.assertEqual(counts.sample(159), 2)
        self.assertEqual(counts.sample(160), 1)
        self.assertEqual(counts.sample(161), 0)
        self.assertEqual((counts.peak, counts.total), (2, 1))

    def test_burst_queued_at_exit_still_trips_limit(self):
        args = SimpleNamespace(per_minute=3, total=5, command=["unused"])
        events = queue.Queue()

        def launch(*args, **kwargs):
            now = time.time()
            for offset in range(3):
                events.put(lookup(now - offset))
            return Mock(poll=Mock(return_value=0), returncode=0)

        with (
            patch.object(subprocess, "check_output", return_value='{"finished":1}'),
            patch.object(subprocess, "Popen", side_effect=launch),
            patch("sys.stderr", new=io.StringIO()),
        ):
            self.assertEqual(GUARD["watch"](args, events, io.StringIO()), 86)

    def test_busy_host_or_missing_stream_prevents_launch(self):
        args = SimpleNamespace(per_minute=1, total=5, command=["unused"])
        snapshot = json.dumps(lookup(time.time())) + '\n{"finished":1}'
        events = queue.Queue()
        with (
            patch.object(subprocess, "check_output", return_value=snapshot),
            patch.object(subprocess, "Popen") as launch,
            patch("sys.stderr", new=io.StringIO()),
        ):
            self.assertEqual(GUARD["watch"](args, events, io.StringIO()), 86)
            events.put(None)
            with self.assertRaisesRegex(RuntimeError, "stream ended"):
                GUARD["watch"](args, events, io.StringIO())
            launch.assert_not_called()

    def test_stop_waits_for_cancellation_after_a_denied_probe(self):
        process = Mock(pid=123)
        process.poll.return_value = None
        with patch("os.killpg", side_effect=[None, PermissionError()]):
            GUARD["stop_group"](process)
        process.wait.assert_called_once_with(timeout=5)
        process.kill.assert_not_called()
