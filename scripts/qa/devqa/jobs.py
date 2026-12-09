# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""The work done after the devices: comparing screenshots and putting them
side by side. Each job is a plain function of paths and numbers, so it runs in
another process (the run's diff pool) at a lower priority than the devices."""

import os
import re

from . import imagediff, machelper


def lower_priority(level):
    """A diff pool process's start: "low" raises its nice value to 10,
    "background" also puts it in macOS's background state (its CPU and disk
    throttled while anything else wants them)."""
    try:
        os.nice(10)
    except OSError:
        pass
    if level == "background":
        background = getattr(os, "PRIO_DARWIN_BG", None)
        which = getattr(os, "PRIO_DARWIN_PROCESS", None)
        if background is not None and which is not None:
            try:
                os.setpriority(which, 0, background)
            except OSError:
                pass


def diff_job(baseline_path, actual_path, diff_path, compare_path, tolerance, masks, max_diff_ratio):
    """Compare a screenshot with its baseline: the result (imagediff.compare's),
    with the diff image written to diff_path and baseline | actual | diff
    side by side to compare_path."""
    baseline = imagediff.load(baseline_path)
    actual = imagediff.load(actual_path)
    result, diff = imagediff.compare(baseline, actual, tolerance=tolerance, masks=masks,
                                     max_diff_ratio=max_diff_ratio)
    if diff is not None:
        imagediff.save_png(diff, diff_path)
        result["diff"] = diff_path
    imagediff.save_png(imagediff.side_by_side([baseline, actual, diff]), compare_path)
    result["compare"] = compare_path
    return result


def _words(texts):
    return {word for text in texts for word in re.findall(r"[0-9a-z]+", text.casefold())}


def platforms_job(shots, out_path, expect_texts=None, min_text_similarity=None, read_text=True):
    """The screenshots of one name on each platform ({platform: path}), side
    by side in out_path (the platforms in sorted order), and, with read_text,
    the text read on each by OCR: expect_texts must be on every one; the
    words in common over the words on any (text_similarity, 0 to 1) must be at
    least min_text_similarity when given."""
    platforms = sorted(shots)
    images = [imagediff.load(shots[platform]) for platform in platforms]
    imagediff.save_png(imagediff.side_by_side(images), out_path)
    result = {"platforms": platforms, "side_by_side": out_path, "passed": True}
    if not read_text:
        return result
    texts = {platform: [item["text"] for item in machelper.ocr(shots[platform])] for platform in platforms}
    result["texts"] = texts
    words = [_words(texts[platform]) for platform in platforms]
    union = set().union(*words)
    common = set.intersection(*words) if words else set()
    result["text_similarity"] = round(len(common) / len(union), 3) if union else 1.0
    result["only_on"] = {platform: sorted(words[i] - common)[:40] for i, platform in enumerate(platforms)}
    problems = []
    for expected in expect_texts or []:
        missing = [platform for platform in platforms
                   if not any(expected.casefold() in text.casefold() for text in texts[platform])]
        if missing:
            problems.append("%r is not on %s" % (expected, " or ".join(missing)))
    if min_text_similarity is not None and result["text_similarity"] < float(min_text_similarity):
        problems.append("text similarity %.3f is under %.3f" % (result["text_similarity"],
                                                                float(min_text_similarity)))
    if problems:
        result["passed"] = False
        result["reason"] = "; ".join(problems)
    return result
