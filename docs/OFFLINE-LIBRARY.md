# Offline library

The distribution starts with no music. Open **Offline Library → Import from USB / Internal Storage** and choose MP3, Ogg or FLAC files through Android's picker. Import creates app-owned copies; it never changes the originals or the active Music Assistant source/queue. Each operation is bounded to 32 files and each file to 64 MiB.

Imported MP3, Ogg and FLAC copies are read for embedded tags without decoding the audio: rows show the track title, then artist and album when present, plus the duration. Embedded front-cover art is cached locally and shown on the stage; a track without artwork keeps the brand fallback. Corrupt, truncated or oversized tags are ignored, so the picker filename and brand art remain usable and import/playback are never blocked.

The browser uses 25-row pages. Highlighting or opening the library is silent. Select a row, then choose **Play** or **Add to Queue**. **Delete Copy** requires confirmation, removes only the app copy and leaves USB/source files unchanged. Import can be cancelled; failed or partial operations show their status. Missing/unsupported files remain unavailable rather than being played as another track.

The first four catalog slots are reserved for compatibility with older installations. The music-free app does not load or restore bundled songs/covers. Existing imported tracks retain indices from four onward, along with their favorites and local queue identities. An unavailable old selected mix falls back to All Tracks without erasing the saved file at startup. Explicit queue playback skips unavailable entries and preserves remaining imported-track order.

Music Assistant streaming remains separate from this library. Buffered audio is temporary playback data, not an offline song download. User-supplied music retains its own terms.
