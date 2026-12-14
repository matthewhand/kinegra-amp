#!/usr/bin/env python3
"""Host-only FLAC playback proof: generated audio -> native decode -> Godot stream."""
import argparse
import os
import subprocess
import tempfile
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', type=Path, required=True)
    parser.add_argument('--godot', required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='kinegra-flac-playback-') as temporary:
        stereo = Path(temporary) / 'stereo.flac'
        mono = Path(temporary) / 'mono.flac'
        for fixture, channels in [(stereo, '2'), (mono, '1')]:
            subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-f', 'lavfi',
                            '-i', 'sine=frequency=440:duration=' + ('0.7' if channels == '2' else '0.5'),
                            '-ar', '44100', '-ac', channels, '-c:a', 'flac', str(fixture)],
                           check=True)
        env = dict(os.environ, FLAC_FIXTURE_STEREO=str(stereo), FLAC_FIXTURE_MONO=str(mono),
                   XDG_DATA_HOME=str(Path(temporary) / 'data'),
                   XDG_CONFIG_HOME=str(Path(temporary) / 'config'),
                   XDG_CACHE_HOME=str(Path(temporary) / 'cache'))
        result = subprocess.run(['xvfb-run', '-a', args.godot, '--path', str(args.app),
                                 '--audio-driver', 'Dummy',
                                 '--script', 'res://tests/test_native_flac_playback.gd'],
                                env=env, capture_output=True, text=True, timeout=120)
        print(result.stdout + result.stderr, flush=True)
        assert result.returncode == 0 and 'FLAC_PLAYBACK_FAILURES=0' in result.stdout
    print('NATIVE_FLAC_PLAYBACK_PASS')


if __name__ == '__main__':
    main()
