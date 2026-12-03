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

- [#15 Read local audio tags and embedded artwork at import](https://github.com/matthewhand/kinegra-amp/issues/15)
- [#16 Add optional crossfade between local tracks](https://github.com/matthewhand/kinegra-amp/issues/16)

Exit criteria: a USB import is browsable by artist and album, shows duration and cover art, and album playback no longer cuts hard between tracks.

## Milestone 2 — Living-room listening

- [#17 Add a sleep timer for TV listening](https://github.com/matthewhand/kinegra-amp/issues/17)

Exit criteria: the timer is reachable with the remote, works for both playback sources, and leaves the stage in a predictable state.

## Milestone 3 — Depth and parity

- [#18 Support Music Assistant queue reordering and paused seek](https://github.com/matthewhand/kinegra-amp/issues/18)
- [#19 Decode FLAC locally instead of transcoding on the helper host](https://github.com/matthewhand/kinegra-amp/issues/19)

Exit criteria: the documented queue gaps are closed behind capability detection, and lossless local files play without a host-side transcode.

## Milestone 4 — Evidence for release

- [#20 Add a host soak gate for long mixed sessions](https://github.com/matthewhand/kinegra-amp/issues/20)

Exit criteria: a 4-hour host run produces a repeatable artifact and fails on leaks, stalls or frame-budget regressions.

## Out of scope

- Opus, AAC/M4A and DSD decode.
- Online metadata lookup, scrobbling or lyrics.
- Hardware-specific tuning for devices other than the original SHIELD; those need a contributor with the hardware.
