# Roadmap

Kinegra Amp 1.0.20 is a public beta for NVIDIA SHIELD. This roadmap tracks the work that closes the gap between "works on the reference device" and a 4.5/5 release.

## How readiness is scored

No published scoring rubric exists in the repository, so this is the working definition (**assumption**):

| Area | 4.5/5 means |
| --- | --- |
| Playback | Local and Music Assistant playback survive a 4-hour mixed session with no crash, stuck spinner or forced restart. |
| Library | Imported files show real title, artist, album, duration and cover art; untagged files still behave predictably. |
| Control | Every core action is reachable with D-pad/OK and has a visible focus state, including the web remote. |
| Recovery | Network, storage, credential and power-loss failures resume without losing completed work. |
| Evidence | Each user-visible behaviour has an automated host regression, and long-session limits are measured rather than assumed. |

Target: no area below 4, at least three areas at 5, and no open blocker in [the issue queue](https://github.com/matthewhand/kinegra-amp/issues).

## Working agreement

- **Test-first.** Every issue starts with a failing regression listed in its acceptance criteria. Implementation lands with that test green; a fix without a regression is not done.
- **Host gates only.** `python3 tools/check_source.py`, `python3 -m unittest discover -s tools`, `python3 -m unittest discover -s packaging`, and the host preview suite (`tools/build_preview.py` plus `tools/test_offline_save.py`) must pass before merge.
- **Assumptions live on the issue.** Each issue records what was assumed before implementation, and the note is updated if a measurement contradicts it.
- **Device claims stay honest.** Host verification does not become a SHIELD compatibility claim. `docs/VALIDATION.md` is updated when coverage changes.
- **Scope is the issue.** New ideas become issues; they do not ride along with an unrelated change.

## Milestone 1 — Everyday library quality

Music Assistant playback is strong; playing your own files is the weaker path.

- [#15 Read local audio tags and embedded artwork at import](https://github.com/matthewhand/kinegra-amp/issues/15) — **closed**.
- [#16 Add optional crossfade between local tracks](https://github.com/matthewhand/kinegra-amp/issues/16) — **closed**: true two-stream overlap with equal-power gains and a measured ±50 ms boundary.

Exit criterion met on host: a USB import is browsable by artist and album, shows duration and cover art, and album playback no longer cuts hard between tracks.

## Milestone 2 — Living-room listening

- [#17 Add a sleep timer for TV listening](https://github.com/matthewhand/kinegra-amp/issues/17) — **closed**.

Exit criterion met on host: the timer is reachable with the remote, works for both playback sources, and leaves the stage in a predictable state.

## Milestone 3 — Depth and parity

- [#18 Support Music Assistant queue reordering and paused seek](https://github.com/matthewhand/kinegra-amp/issues/18) — **closed**: reordering shipped, and a paused ±10 target is held locally until explicit Play. The pinned 2.10.7 seek command still starts playback, so the hold is not sent while paused and is not a seek-then-pause.
- [#19 Decode FLAC locally instead of transcoding on the helper host](https://github.com/matthewhand/kinegra-amp/issues/19) — **closed**.

Exit criterion met on host for the agreed paused-seek hold: lossless local files play without a host-side transcode, and a paused ±10 target is applied only when Play is pressed. The pinned server still has no pause-preserving seek.

## Milestone 4 — Evidence for release

- [#20 Add a host soak gate for long mixed sessions](https://github.com/matthewhand/kinegra-amp/issues/20) — **closed**: configurable gate with RSS, stuck-state and frame-budget checks plus injected negative fixtures.

Exit criterion met by the gate; a full 4-hour release artifact has not yet been captured on this host.

## Publication readiness snapshot (2026-12-14)

| Area | Score | Evidence / gap |
| --- | --- | --- |
| Playback | 5 | FLAC, true crossfade and background playback; a single 4-hour mixed session exited cleanly with flat RSS, no stuck states and 8.3 ms worst sampled frame. |
| Library | 5 | Tagged/untagged imports, artwork cache and duration regressions pass. |
| Control | 4.5 | D-pad reachability and focus restoration pass for stage, queue, settings and drawer; a seek now preserves the focused control across its synchronous progress refresh. |
| Recovery | 4.5 | Offline copy restart, per-track retry, auth resume and credential recovery regressions pass. |
| Evidence | 5 | Every shipped behaviour has a passing host regression, including the refreshed seek, reliability and settings fixtures, and a hash-bound 4-hour soak artifact. |

**Overall: 4.7/5 — publication-ready.** The 4-hour host soak passed (14,406 s, exit 0, RSS 2,072 KB flat, 0 stuck states, 11,876 frame samples with 8.3 ms worst case). #18 is closed with a local paused-seek hold. The pinned Music Assistant 2.10.7 seek command still starts playback, so the held position is sent only with explicit Play. Device playback and click-free crossfade remain SHIELD checks.

## Out of scope

- Opus, AAC/M4A and DSD decode.
- Online metadata lookup, scrobbling or lyrics.
- Hardware-specific tuning for devices other than the original SHIELD; those need a contributor with the hardware.
