#!/usr/bin/env python3
"""Local MP3/Ogg copies keep their embedded tags and cover art byte-identically."""
import importlib.util
import hashlib
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("offline_source", ROOT / "clients/offline_source.py")
offline_source = importlib.util.module_from_spec(spec)
spec.loader.exec_module(offline_source)

def be32(value):
    return value.to_bytes(4, "big")

def synchsafe(value):
    return bytes(((value >> 21) & 127, (value >> 14) & 127, (value >> 7) & 127, value & 127))

def frame(name, payload):
    return name.encode() + be32(len(payload)) + b"\x00\x00" + payload

def tagged_mp3(cover):
    picture = b"\x00image/png\x00" + b"\x03\x00" + cover
    body = frame("TIT2", b"\x00Tagged title") + frame("TPE1", b"\x00Tagged artist") + frame("APIC", picture)
    return b"ID3\x03\x00\x00" + synchsafe(len(body)) + body + b"\xff\xfb\x90\x00" + b"\x00" * 413

class SourceTagCopyTest(unittest.TestCase):
    def test_mp3_copy_preserves_tags_and_cover(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            music = root / "music"
            music.mkdir()
            cover = b"\x89PNG\r\n\x1a\n" + b"synthetic-cover-bytes"
            audio = tagged_mp3(cover)
            (music / "tagged.mp3").write_bytes(audio)
            source = offline_source.Source(music, root / "cache", "synthetic-key", ["127.0.0.1"])
            value = source.prepare("tagged.mp3")
            cached = (root / "cache" / value["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(audio).hexdigest(), value["sha256"])
            self.assertEqual(len(audio), value["bytes"])
            self.assertEqual(audio, cached, "copy must stay byte-identical")
            self.assertIn(b"Tagged artist", cached)
            self.assertIn(cover, cached)
            again = source.prepare("tagged.mp3")
            self.assertEqual(value, again, "repeat request reuses the identical copy")

    def test_ogg_copy_preserves_vorbis_comment(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            music = root / "music"
            music.mkdir()
            comment = b"\x03vorbis" + (4).to_bytes(4, "little") + b"test" + (1).to_bytes(4, "little")
            entry = b"ARTIST=Ogg artist"
            comment += len(entry).to_bytes(4, "little") + entry + b"\x01"
            audio = b"OggS" + b"\x00" * 22 + b"\x01" + bytes([len(comment)]) + comment
            (music / "tagged.ogg").write_bytes(audio)
            source = offline_source.Source(music, root / "cache", "synthetic-key", ["127.0.0.1"])
            value = source.prepare("tagged.ogg")
            cached = (root / "cache" / value["file"]).read_bytes()
            self.assertEqual(audio, cached)
            self.assertIn(b"ARTIST=Ogg artist", cached)

if __name__ == "__main__":
    unittest.main()
