# Testing and compatibility

## Run checks

```sh
python3 tools/check_source.py
python3 -m unittest discover -s tools
python3 -m unittest discover -s packaging
```

[Host checks](BUILDING.md#host-checks) run selected Godot regressions with generated music/artwork, fictional metadata, isolated state and Dummy audio. They cover library/queue actions, direct Play and pairing/reconnect, buffering/recovery, local imports, offline copying, artwork and layout. Browser and loopback CLI checks cover authentication, origin restrictions, bounded requests and ambiguous responses.

Music Assistant queue-move regressions cover adjacent unbuffered rows, stale identities, TV focus and unchanged order before acknowledgement, authenticated browser/API operations, request deduplication, and CLI snapshot handles. An unknown schema disables reordering. Paused-seek regressions keep `player_queues/seek` from running while paused, hold ±10 seconds locally, reject radio, live and untimed items, and send the held position only after Play when the fresh paused item still matches. These use a synthetic server; the supported API contract was checked against Music Assistant 2.10.7 source, not a live installation.

TV D-pad regressions cover reachability from Play to the transport, Queue and Settings in normal and large text, visible focus, and returning focus to the invoking control when an overlay closes. Host checks synthesize key events and drain buffered pointer input before traversal; physical remote input remains a device check.

Local-library regressions cover bounded ID3v2.3/2.4, ID3v1 and Vorbis-comment parsing (including UTF-16, lying frame lengths, truncated tags and oversized covers), catalog v1→v2 migration, cover-blob caching and missing-blob recovery, tagged/untagged rows, and the offline copy helper keeping MP3/Ogg/FLAC tags and bytes identical. Native FLAC regressions cover 16/24-bit and multiple rates with generated audio, malformed streams, duration and decoded PCM through the host ABI.

Local crossfade regressions cover the bounded equal-power curve (constant power across the boundary), skip rules (off, Music Assistant sources, manual seeks, last track, tracks shorter than twice the fade), the dedicated versioned preference file, corrupt-file preservation, and Settings reachability at normal and large text. A host integration fixture with generated tones and Dummy audio now starts the incoming track on a second decoder while the outgoing one drains, and checks the measured overlap is within ±50 ms of the requested fade, that both streams stay audible together with constant summed power, that the incoming stream starts from silence and the outgoing stream ends at silence, and that playback continues on the promoted track. Audible clicks and device-specific gap measurements remain a device check.

Sleep-timer regressions use an injected millisecond clock instead of waiting: option bounds, replacement, cancel, single expiry and reversed-clock clamping. Host layout checks cover the stage control and its remaining-time label in normal and large text at portrait, standard and ultrawide sizes; because synthetic D-pad key events are not delivered by the unfocused host window, activation is exercised through the focused control's pressed signal, and physical remote input remains a device check.

App-volume regressions distinguish a missing first-run setting from an unreadable one: missing uses full app level; unreadable starts Amp muted, warns immediately and remains unchanged until explicit repair. Repair preserves the damaged record, saves the selected level and restores focus to the slider. These checks never change the system audio bus. Settings reachability covers normal/large text across portrait, standard and ultrawide host layouts, including D-pad movement between gesture controls.

The Android builder verifies pinned source/dependency inputs, package/version, release settings, licences, native hashes and 16 KiB alignment. Signing is separate. Published binaries and source archives are bound to their release tag; later main-branch changes are not a replacement for those files.

## Device coverage

Tested on an original NVIDIA SHIELD with SHIELD Experience 9.x (Android 11), a 3440 × 1440 display and one Razer USB webcam, including in-app Music Assistant playback with webcam tracking. Other cameras, controllers, firmware, physical standard-TV/portrait layouts and sustained combined-load sessions have limited coverage. Contributions and reproducible reports are welcome.

Webcam avatars consume external body landmarks; no inference model is bundled. Head pose is approximate, tracking can jitter or lose a body, and gestures remain experimental.

Bulk offline queue copying is experimental. Temporary errors retry with a limit per track. Interrupted copies retain a checkpoint and verified byte ranges when using the current file-source helper. [Offline copying](OFFLINE-COPYING.md).

The release soak was run for 4 hours (`--hours 4`) on the shipped host preview with isolated state: 14,406 s wall time, exit code 0, RSS flat at 2,072 KB, 0 stuck markers and 11,876 frame samples with an 8.3 ms worst case. The JSON artifact is `build/host-preview/soak-release/soak_1797296263.json` (SHA-256 `7731bba061064476b1cc48d503101d7bd9fa9d9d4700bdf01c9f71343b26862d`). The host soak gate uses `python3 tools/soak_preview.py`: the default 20-minute run stays under 20 minutes and a release gate uses `--hours 4`. It cycles local playback, visuals, queue changes and background/foreground on generated media with Dummy audio, samples process RSS after a two-sample warmup and parses frame/state markers from the fixture. The gate fails non-zero on a non-zero Godot exit, RSS growth above 15% after warmup, any stuck-state marker, or more than 5% of sampled frames above 33 ms. Injected `--fault stuck` and `--fault slow` runs plus unit tests for the evaluator prove the gate fails; an allocation-leak sample is covered by `tools/test_soak_preview.py`. Each run writes a JSON artifact and a log under the preview's `soak/` and `logs/` directories. Physical devices, thermal state and webcam stress remain out of scope.

Host fixtures written against the retired bundled sample store have been refreshed for the music-free distribution: `test_offline_seek.gd`, `test_offline_playback_reliability.gd`, `test_music_first_offline.gd` and `test_settings_control_reachability.gd` now use generated fixture streams and pass. Settings activation is exercised through the focused control's callback rather than synthetic keys, which the unfocused host window does not deliver. A seek preserves the focused control across its synchronous progress refresh.

Reports should include app/server versions, device, input method, layout, duration and reproduction steps. Remove credentials, private addresses, access URLs, personalized library data and camera imagery.
