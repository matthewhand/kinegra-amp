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
        self.assertEqual(proc.wait.call_args_list, [call(timeout=20), call(timeout=5)])

    def test_group_permission_failure_falls_back_to_signaling_leader(self):
        proc = Mock(pid=1234)
        proc.poll.return_value = None
        proc.wait.side_effect = [subprocess.TimeoutExpired('preview', 20), -9]

        with patch.object(soak_preview.os, 'killpg', side_effect=PermissionError):
            self.assertIn('cleanup of child processes unverified', soak_preview._stop_soak(proc))

        self.assertEqual(proc.send_signal.call_args_list, [
            call(signal.SIGTERM), call(signal.SIGKILL),
        ])
        self.assertEqual(proc.wait.call_args_list, [call(timeout=20), call(timeout=5)])

    def test_leader_permission_failure_returns_diagnostic(self):
        proc = Mock(pid=1234)
        proc.poll.return_value = None
        proc.send_signal.side_effect = PermissionError('permission denied')

        with patch.object(soak_preview.os, 'killpg', side_effect=PermissionError):
            self.assertIn('Could not reap soak preview 1234', soak_preview._stop_soak(proc))

        proc.wait.assert_not_called()


if __name__ == '__main__':
    unittest.main()
