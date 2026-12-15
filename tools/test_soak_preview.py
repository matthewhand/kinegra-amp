#!/usr/bin/env python3
"""Fast unit checks for the soak gate itself (no Godot run)."""
import signal
import subprocess
import unittest
from unittest.mock import Mock, call, patch

if __package__:
    from . import soak_preview
else:
    import soak_preview


class SoakGateTests(unittest.TestCase):
    def base(self, **changes):
        value = {'exit_code': 0, 'rss_growth_pct': 4.0,
                 'stuck_count': 0, 'frame_times_ms': [16.0] * 100}
        value.update(changes)
        return value

    def test_healthy_session_passes(self):
        self.assertEqual(soak_preview.evaluate(self.base()), [])

    def test_allocation_leak_fails(self):
        reasons = soak_preview.evaluate(self.base(rss_growth_pct=20.0))
        self.assertTrue(any('RSS growth' in reason for reason in reasons))

    def test_stuck_state_fails(self):
        reasons = soak_preview.evaluate(self.base(stuck_count=1))
        self.assertTrue(any('stuck' in reason for reason in reasons))

    def test_sustained_slow_frames_fail(self):
        reasons = soak_preview.evaluate(self.base(frame_times_ms=[50.0] * 10))
        self.assertTrue(any('frames exceed' in reason for reason in reasons))

    def test_crash_fails(self):
        self.assertTrue(soak_preview.evaluate(self.base(exit_code=1)))


class SoakShutdownTests(unittest.TestCase):
    def test_unresponsive_child_is_killed_and_reaped(self):
        proc = Mock(pid=1234)
        proc.poll.return_value = None
        proc.wait.side_effect = [subprocess.TimeoutExpired('preview', 20), -9]

        with patch.object(soak_preview.os, 'killpg') as kill_group:
            soak_preview._stop_soak(proc)

        self.assertEqual(kill_group.call_args_list, [
            call(proc.pid, signal.SIGTERM), call(proc.pid, signal.SIGKILL),
        ])
        self.assertEqual(proc.wait.call_args_list, [call(timeout=20), call()])


if __name__ == '__main__':
    unittest.main()
