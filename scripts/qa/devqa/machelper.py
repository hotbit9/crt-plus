# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""The Swift helper (macos_helper.swift): text in a screenshot (Vision), the
Mac's audio devices, a clip played into one. Built with swiftc the first time
it is needed, kept in ~/Library/Caches/devqa by the hash of its source, so a
changed source is built again and an unchanged one never."""

import hashlib
import json
import os
import threading

from .util import Fail, run

SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "macos_helper.swift")
CACHE = os.path.expanduser("~/Library/Caches/devqa")

_lock = threading.Lock()
_built = None


def helper():
    """The helper's path, built first if need be."""
    global _built
    with _lock:
        if _built:
            return _built
        with open(SOURCE, "rb") as handle:
            digest = hashlib.sha256(handle.read()).hexdigest()[:16]
        path = os.path.join(CACHE, "helper-" + digest)
        if not os.access(path, os.X_OK):
            os.makedirs(CACHE, exist_ok=True)
            tmp = path + ".building-%d" % os.getpid()
            # Nice: building it competes with nothing the tests measure.
            run(["/usr/bin/nice", "-n", "10", "/usr/bin/xcrun", "swiftc", "-O", "-o", tmp, SOURCE], timeout=600)
            os.replace(tmp, path)
        _built = path
        return path


def ocr(image_path):
    """The text Vision reads in the image: [{"text", "confidence", "x", "y",
    "w", "h"}], in the image's pixels from its top left."""
    _code, out, _err = run([helper(), "ocr", image_path], timeout=120)
    try:
        return json.loads(out)
    except ValueError:
        raise Fail("the text recognition helper answered no JSON")


def audio_devices():
    _code, out, _err = run([helper(), "audio-devices"], timeout=30)
    return json.loads(out)


def play(clip, device):
    """Play `clip` (any file Core Audio reads: WAV, AIFF, CAF, M4A, MP3) to
    the output device `device`, by its uid or name; returns its length in
    seconds once it has played."""
    _code, out, _err = run([helper(), "play", clip, device], timeout=600)
    return json.loads(out).get("seconds")
