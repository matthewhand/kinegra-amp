#!/usr/bin/env python3
"""Long-session host preview soak gate.

Runs the isolated preview under Godot 3.6.3 with Dummy audio, samples RSS and
parses the fixture's frame/state markers into a JSON artifact. The harness is
not a `test_*.py` module, so normal unit discovery stays fast.

Usage: python3 tools/soak_preview.py [--hours N] [--duration SECONDS]
                                    [--out DIR] [--fail-fast] [--fault stuck|slow]
"""
import argparse
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

MAX_FRAME_MS = 33.0
MAX_RSS_GROWTH_PCT = 15.0
WARMUP_SAMPLES = 2


def evaluate(artifact):
    """Pure gate evaluation; negative fixtures call this directly."""
    reasons = []
    if artifact.get('exit_code') not in (0, None):
        reasons.append(f"Godot exited with code {artifact['exit_code']}")
    growth = artifact.get('rss_growth_pct')
    if growth is not None and growth > MAX_RSS_GROWTH_PCT:
        reasons.append(f"RSS growth {growth:.1f}% exceeds {MAX_RSS_GROWTH_PCT:.0f}%")
    if artifact.get('stuck_count', 0) > 0:
        reasons.append(f"Detected {artifact['stuck_count']} stuck states")
    frames = artifact.get('frame_times_ms') or []
    slow = [value for value in frames if value > MAX_FRAME_MS]
    if frames and len(slow) > max(1, len(frames) // 20):
        reasons.append(f"{len(slow)}/{len(frames)} frames exceed {MAX_FRAME_MS:.0f}ms")
    return reasons


def _parse_log(text, result):
    for line in text.splitlines():
        if line.startswith('FRAME_TIME:'):
            try:
                result['frame_times_ms'].append(float(line.split(':', 1)[1]))
            except ValueError:
                pass
        elif line.startswith('PLAYBACK_STATE:'):
            result['final_playback_state'] = line.split(':', 1)[1].strip()
        elif line.startswith('QUEUE_STATE:'):
            result['final_queue_state'] = line.split(':', 1)[1].strip()
        elif 'STUCK_DETECTED' in line:
            result['stuck_count'] += 1


def _signal_soak(proc, sig):
    try:
        os.killpg(proc.pid, sig)
    except ProcessLookupError:
        pass
    except PermissionError:
        proc.send_signal(sig)
        return False
    return True


def _stop_soak(proc):
    if proc.poll() is not None:
        return None
    try:
        group_signaled = _signal_soak(proc, signal.SIGTERM)
        try:
            proc.wait(timeout=20)
        except subprocess.TimeoutExpired:
            group_killed = _signal_soak(proc, signal.SIGKILL)
            group_signaled = group_signaled and group_killed
            proc.wait(timeout=5)
    except (PermissionError, subprocess.TimeoutExpired) as error:
        return f'Could not reap soak preview {proc.pid}: {error}'
    if not group_signaled:
        return f'Permission denied signaling soak preview group {proc.pid}; cleanup of child processes unverified'
    return None


def run_soak(hours=0.33, duration_s=None, out_dir=None, fail_fast=False, fault=''):
    root = Path(__file__).resolve().parents[1]
    app = Path(os.environ.get('SOAK_APP') or root / 'build/host-preview/app')
    godot = Path(os.environ.get('GODOT_BIN') or root / '.state/toolchain/Godot_v3.6.3-stable_linux_headless.64')
    if not app.is_dir() or not godot.is_file():
        return {'error': f'Preview app or Godot binary missing: {app} / {godot}'}
    script = app / 'tests/test_soak_mixed_session.gd'
    if not script.is_file():
        return {'error': f'Soak fixture missing: {script}'}

    session_s = float(duration_s) if duration_s else hours * 3600.0
    log_dir = app.parent / 'logs'
    log_dir.mkdir(parents=True, exist_ok=True)
    log_file = log_dir / f'soak_{int(time.time())}.log'
    out = Path(out_dir) if out_dir else app.parent / 'soak'
    out.mkdir(parents=True, exist_ok=True)

    env = dict(os.environ, METHEXIS_SOURCE_TEST='1',
               SOAK_DURATION_S=f'{session_s:.3f}', SOAK_FAULT=fault)
    cmd = ['xvfb-run', '-a', str(godot), '--path', str(app), '--audio-driver', 'Dummy',
           '--script', 'res://tests/test_soak_mixed_session.gd']
    started = time.time()
    rss = []
    with log_file.open('wb') as log:
        proc = subprocess.Popen(cmd, cwd=str(root), env=env, stdout=log,
                                stderr=subprocess.STDOUT, start_new_session=True)
        try:
            while time.time() - started < session_s + 15.0 and proc.poll() is None:
                try:
                    status = Path(f'/proc/{proc.pid}/status').read_text()
                    rss.append(int(status.split('VmRSS:')[1].split()[0]))
                except (OSError, IndexError, ValueError):
                    pass
                if fail_fast and 'STUCK_DETECTED' in log_file.read_text(errors='replace'):
                    break
                time.sleep(5)
        finally:
            cleanup_error = _stop_soak(proc)
    if cleanup_error:
        return {'error': cleanup_error}
    sample = rss[WARMUP_SAMPLES:] if len(rss) > WARMUP_SAMPLES else []
    result = {
        'duration_s': round(time.time() - started, 3),
        'target_s': round(session_s, 3),
        'exit_code': proc.returncode,
        'rss_start_kb': rss[WARMUP_SAMPLES] if len(rss) > WARMUP_SAMPLES else (rss[0] if rss else None),
        'rss_end_kb': rss[-1] if rss else None,
        'rss_growth_pct': (((rss[-1] - sample[0]) / sample[0]) * 100)
                          if sample and sample[0] > 0 else None,
        'frame_times_ms': [], 'stuck_count': 0,
        'final_playback_state': None, 'final_queue_state': None,
        'log_path': str(log_file), 'fault': fault,
    }
    _parse_log(log_file.read_text(errors='replace'), result)
    result['fail_reasons'] = evaluate(result)
    result['passed'] = not result['fail_reasons']
    artifact_file = out / f'soak_{int(started)}.json'
    artifact_file.write_text(json.dumps(result, indent=2) + '\n')
    result['artifact_path'] = str(artifact_file)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--hours', type=float, default=0.33)
    parser.add_argument('--duration', type=float, default=None, help='Override session length in seconds')
    parser.add_argument('--out', type=str, default=None)
    parser.add_argument('--fail-fast', action='store_true')
    parser.add_argument('--fault', choices=['', 'stuck', 'slow'], default='')
    args = parser.parse_args()
    if not 0 < args.hours <= 8:
        print('Hours must be between 0 and 8', file=sys.stderr)
        return 1
    if args.duration is not None and not 1 <= args.duration <= 8 * 3600:
        print('Duration must be between 1 and 28800 seconds', file=sys.stderr)
        return 1
    result = run_soak(args.hours, args.duration, args.out, args.fail_fast, args.fault)
    if 'error' in result:
        print(f"ERROR: {result['error']}", file=sys.stderr)
        return 1
    print(f"Soak {'passed' if result['passed'] else 'FAILED'}: "
          f"duration={result['duration_s']:.0f}s artifact={result['artifact_path']}")
    for reason in result['fail_reasons']:
        print(f"  FAIL: {reason}", file=sys.stderr)
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
