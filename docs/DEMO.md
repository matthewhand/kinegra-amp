# Demonstration media

The [silent demo](readme/kinegra-amp-hero.gif) was stitched from 96 screenshots of a running Godot 3.6.3 desktop preview on Linux, using source based on the 1.0.19 beta. The [still image](readme/kinegra-amp-preview.png) is the ninth captured screenshot, before the queue opens. This is a desktop capture, not validation of the released Android APK. For device and streaming coverage, see [Testing and compatibility](VALIDATION.md).

The animation starts on the local player with playback controls and procedural dancers. It opens the three-track queue, switches to fullscreen artwork with remote shortcuts, then shows artwork without the animated scene.

The preview fixture generates its own tones and geometric cover art and uses fictional track labels. Dancer animation is procedural; no camera, account, household, Music Assistant server or private music library is accessed. The fixture uses isolated user data and a Dummy audio driver. Its temporary samples are not part of the Android release.

Original hero media and artwork use the project MIT licence. [Kinegra Amp branding artwork](branding/kinegra-amp-banner.png) · [Artwork provenance](branding/README.md)

## Reproduce the animation

With the documented Linux host dependencies, run:

```sh
python3 tools/capture_hero.py --godot /opt/godot/Godot_v3.6.3-stable_x11.64 --output build/hero-capture
```

The command creates a new isolated fixture and user-data directory, captures 96 frames at six frames per second, and adds a visible synthetic-preview caption. It does not overwrite the README asset automatically.
