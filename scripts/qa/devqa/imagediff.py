# Copyright (c) 2026 Alex Fabri
# https://crtplus.fromhelloworld.com
# https://github.com/hotbit9
"""Screenshots compared, with Python's standard library alone.

An Image is width x height RGBA pixels, 8 bits each, in a bytearray. A PNG is
read through macOS's sips, which turns it into an uncompressed BMP that is
fast to read here (a pure-Python PNG decoder is slow at a phone screen's
millions of pixels), or with decode_png for small ones and where sips fails.
PNGs are written here, rows unfiltered, through zlib.
"""

import os
import struct
import subprocess
import tempfile
import zlib

from .util import Fail

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


class Image:
    __slots__ = ("width", "height", "pixels")

    def __init__(self, width, height, pixels=None):
        self.width = width
        self.height = height
        self.pixels = pixels if pixels is not None else bytearray(width * height * 4)
        if len(self.pixels) != width * height * 4:
            raise Fail("an image of %dx%d needs %d bytes, not %d" % (width, height, width * height * 4,
                                                                    len(self.pixels)))

    def row(self, y):
        start = y * self.width * 4
        return self.pixels[start:start + self.width * 4]

    def pixel(self, x, y):
        i = (y * self.width + x) * 4
        return tuple(self.pixels[i:i + 4])

    def copy(self):
        return Image(self.width, self.height, bytearray(self.pixels))


# ---- reading ----------------------------------------------------------------------------

def load(path):
    """The image in PNG file `path`."""
    with open(path, "rb") as handle:
        head = handle.read(8)
    if head != PNG_SIGNATURE:
        raise Fail("%s is not a PNG" % path)
    try:
        return _load_with_sips(path)
    except Fail:
        with open(path, "rb") as handle:
            return decode_png(handle.read())


def _load_with_sips(path):
    with tempfile.TemporaryDirectory(prefix="devqa-") as folder:
        bmp = os.path.join(folder, "image.bmp")
        try:
            done = subprocess.run(["/usr/bin/sips", "-s", "format", "bmp", path, "--out", bmp],
                                  capture_output=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired) as error:
            raise Fail("sips could not convert %s: %s" % (path, error))
        if done.returncode != 0 or not os.path.exists(bmp):
            raise Fail("sips could not convert %s" % path)
        with open(bmp, "rb") as handle:
            return decode_bmp(handle.read())


def decode_bmp(data):
    """An uncompressed BMP, 24 or 32 bits a pixel (sips writes 32, BGRA, with
    a BITMAPV5 header and BI_BITFIELDS: measured), as an Image."""
    if data[:2] != b"BM" or len(data) < 54:
        raise Fail("not a BMP")
    offset = struct.unpack_from("<I", data, 10)[0]
    header = struct.unpack_from("<I", data, 14)[0]
    width, height, _planes, bits, compression = struct.unpack_from("<iiHHI", data, 18)
    top_down = height < 0
    height = abs(height)
    if bits not in (24, 32) or compression not in (0, 3) or width <= 0:
        raise Fail("a BMP of %d bits, compression %d, is not read here" % (bits, compression))
    # Which byte of a pixel holds each channel: BGRA unless masks say other.
    order = {"r": 2, "g": 1, "b": 0, "a": 3 if bits == 32 else None}
    if compression == 3 and header >= 52:
        masks = struct.unpack_from("<IIII" if header >= 56 else "<III", data, 54)
        for name, mask in zip("rgba", masks):
            if mask == 0:
                order[name] = None
                continue
            if mask not in (0xFF, 0xFF00, 0xFF0000, 0xFF000000):
                raise Fail("a BMP with channel mask %#x is not read here" % mask)
            order[name] = {0xFF: 0, 0xFF00: 1, 0xFF0000: 2, 0xFF000000: 3}[mask]
    if compression == 0 and bits == 32:
        order["a"] = None   # BI_RGB's fourth byte is unused
    step = bits // 8
    stride = (width * step + 3) & ~3
    image = Image(width, height)
    out = image.pixels
    for y in range(height):
        source_row = y if top_down else height - 1 - y
        start = offset + source_row * stride
        row = data[start:start + width * step]
        if len(row) != width * step:
            raise Fail("the BMP is cut short")
        target = y * width * 4
        line = bytearray(width * 4)
        for channel, index in (("r", 0), ("g", 1), ("b", 2)):
            line[index::4] = row[order[channel]::step]
        if order["a"] is None:
            line[3::4] = b"\xff" * width
        else:
            line[3::4] = row[order["a"]::step]
        out[target:target + width * 4] = line
    return image


def decode_png(data):
    """A PNG of 8 bits a channel, grey, grey and alpha, RGB or RGBA, not
    interlaced, as an Image. Pure Python: for small images, and where sips
    fails."""
    if data[:8] != PNG_SIGNATURE:
        raise Fail("not a PNG")
    position = 8
    idat = bytearray()
    width = height = bit_depth = color_type = interlace = None
    while position < len(data):
        length, kind = struct.unpack_from(">I4s", data, position)
        body = data[position + 8:position + 8 + length]
        position += 12 + length
        if kind == b"IHDR":
            width, height, bit_depth, color_type, _c, _f, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
    if width is None:
        raise Fail("the PNG has no header")
    channels = {0: 1, 2: 3, 4: 2, 6: 4}.get(color_type)
    if bit_depth != 8 or channels is None or interlace:
        raise Fail("a PNG of bit depth %s, colour type %s, interlace %s is not read here"
                   % (bit_depth, color_type, interlace))
    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    previous = bytearray(stride)
    image = Image(width, height)
    position = 0
    for y in range(height):
        kind = raw[position]
        line = bytearray(raw[position + 1:position + 1 + stride])
        position += 1 + stride
        _unfilter(kind, line, previous, channels)
        image.pixels[y * width * 4:(y + 1) * width * 4] = _to_rgba(line, channels, width)
        previous = line
    return image


def _unfilter(kind, line, previous, step):
    if kind == 0:
        return
    if kind == 1:
        for i in range(step, len(line)):
            line[i] = (line[i] + line[i - step]) & 0xFF
    elif kind == 2:
        for i in range(len(line)):
            line[i] = (line[i] + previous[i]) & 0xFF
    elif kind == 3:
        for i in range(len(line)):
            left = line[i - step] if i >= step else 0
            line[i] = (line[i] + ((left + previous[i]) >> 1)) & 0xFF
    elif kind == 4:
        for i in range(len(line)):
            a = line[i - step] if i >= step else 0
            b = previous[i]
            c = previous[i - step] if i >= step else 0
            p = a + b - c
            pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
            line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 0xFF
    else:
        raise Fail("a PNG row with filter %d" % kind)


def _to_rgba(line, channels, width):
    if channels == 4:
        return line
    out = bytearray(width * 4)
    if channels == 3:
        out[0::4], out[1::4], out[2::4] = line[0::3], line[1::3], line[2::3]
        out[3::4] = b"\xff" * width
    elif channels == 2:
        out[0::4] = out[1::4] = out[2::4] = line[0::2]
        out[3::4] = line[1::2]
    else:
        out[0::4] = out[1::4] = out[2::4] = line
        out[3::4] = b"\xff" * width
    return out


# ---- writing ----------------------------------------------------------------------------

def save_png(image, path):
    raw = bytearray()
    stride = image.width * 4
    for y in range(image.height):
        raw.append(0)
        raw += image.pixels[y * stride:(y + 1) * stride]

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    data = (PNG_SIGNATURE + chunk(b"IHDR", struct.pack(">IIBBBBB", image.width, image.height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b""))
    tmp = path + ".tmp"
    with open(tmp, "wb") as handle:
        handle.write(data)
    os.replace(tmp, path)


# ---- comparing --------------------------------------------------------------------------

def mask_rects(masks, width, height):
    """Each of `masks` as a pixel rectangle (x, y, w, h) inside the image: a
    list [x, y, w, h] or {"rect": [...]} in pixels, {"frac": [...]} in
    fractions of the image's width and height."""
    rects = []
    for mask in masks or []:
        if isinstance(mask, dict) and "frac" in mask:
            fx, fy, fw, fh = mask["frac"]
            rect = (round(fx * width), round(fy * height), round(fw * width), round(fh * height))
        else:
            rect = tuple(int(v) for v in (mask["rect"] if isinstance(mask, dict) else mask))
        if len(rect) != 4:
            raise Fail("a mask is [x, y, w, h], {\"rect\": [x, y, w, h]} or {\"frac\": [x, y, w, h]}")
        x, y, w, h = rect
        x0, y0 = max(0, x), max(0, y)
        x1, y1 = min(width, x + w), min(height, y + h)
        if x1 > x0 and y1 > y0:
            rects.append((x0, y0, x1 - x0, y1 - y0))
    return rects


def _blank(image, rects):
    for x, y, w, h in rects:
        zero = bytes(w * 4)
        for row in range(y, y + h):
            start = (row * image.width + x) * 4
            image.pixels[start:start + w * 4] = zero


# Dims a pixel's colour for the diff image's background: what did not change
# is washed out, so what did shows.
_DIM = bytes((v // 3 + 170) for v in range(256))
_DARK = bytes((v // 4) for v in range(256))


def compare(baseline, actual, tolerance=8, masks=None, max_diff_ratio=0.001):
    """Compare two images pixel by pixel, alpha left out: a pixel differs
    when a colour channel differs by more than `tolerance` (0 to 255). Masked
    rectangles (mask_rects) are left out of both. Passes when the differing
    pixels are at most `max_diff_ratio` of those compared. Returns a dict, and
    the diff image (the baseline washed out, differing pixels red, masks
    dark), or None for it when the sizes differ."""
    result = {"baseline_size": [baseline.width, baseline.height], "actual_size": [actual.width, actual.height],
              "tolerance": tolerance, "max_diff_ratio": max_diff_ratio}
    if (baseline.width, baseline.height) != (actual.width, actual.height):
        result.update(passed=False, same_size=False, diff_pixels=None, diff_ratio=None,
                      reason="the sizes differ: baseline %dx%d, actual %dx%d"
                             % (baseline.width, baseline.height, actual.width, actual.height))
        return result, None
    width, height = baseline.width, baseline.height
    rects = mask_rects(masks, width, height)
    a, b = baseline, actual
    if rects:
        a, b = baseline.copy(), actual.copy()
        _blank(a, rects)
        _blank(b, rects)
    diff = Image(width, height, bytearray(baseline.pixels.translate(_DIM)))
    stride = width * 4
    differing = 0
    max_delta = 0
    box = None
    pa, pb, pd = a.pixels, b.pixels, diff.pixels
    for y in range(height):
        start = y * stride
        if pa[start:start + stride] == pb[start:start + stride]:
            continue
        for x in range(width):
            i = start + x * 4
            delta = max(abs(pa[i] - pb[i]), abs(pa[i + 1] - pb[i + 1]), abs(pa[i + 2] - pb[i + 2]))
            if delta > max_delta:
                max_delta = delta
            if delta > tolerance:
                differing += 1
                pd[i:i + 4] = b"\xff\x00\x00\xff"
                box = (x, y, x, y) if box is None else (min(box[0], x), min(box[1], y), max(box[2], x),
                                                         max(box[3], y))
    for x, y, w, h in rects:
        for row in range(y, y + h):
            s = (row * width + x) * 4
            pd[s:s + w * 4] = bytes(baseline.pixels[s:s + w * 4]).translate(_DARK)
    masked = sum(w * h for _x, _y, w, h in rects)
    compared = max(1, width * height - masked)
    ratio = differing / compared
    result.update(same_size=True, diff_pixels=differing, compared_pixels=compared, diff_ratio=round(ratio, 6),
                  max_delta=max_delta, passed=ratio <= max_diff_ratio,
                  diff_box=None if box is None else [box[0], box[1], box[2] - box[0] + 1, box[3] - box[1] + 1])
    if not result["passed"]:
        result["reason"] = "%d pixels differ (%.4f%% of those compared, more than %.4f%%)" % (
            differing, ratio * 100, max_diff_ratio * 100)
    return result, diff


# ---- composing --------------------------------------------------------------------------

def scale(image, width, height):
    """`image` at width x height, nearest neighbour: for showing, not comparing."""
    if (width, height) == (image.width, image.height):
        return image
    out = Image(width, height)
    xmap = [min(image.width - 1, (x * image.width) // width) for x in range(width)]
    stride = image.width * 4
    last_source, last_row = None, None
    for y in range(height):
        source = min(image.height - 1, (y * image.height) // height)
        if source != last_source:
            row = image.pixels[source * stride:(source + 1) * stride]
            pixels = [bytes(row[i * 4:i * 4 + 4]) for i in range(image.width)]
            last_row = b"".join(pixels[x] for x in xmap)
            last_source = source
        out.pixels[y * width * 4:(y + 1) * width * 4] = last_row
    return out


def side_by_side(images, height=None, gap=24, background=(32, 32, 32, 255)):
    """`images` next to each other, each scaled to `height` (the shortest's
    by default) keeping its proportions, `gap` pixels apart."""
    images = [image for image in images if image is not None]
    if not images:
        raise Fail("nothing to put side by side")
    height = height or min(image.height for image in images)
    scaled = [scale(image, max(1, round(image.width * height / image.height)), height) for image in images]
    width = sum(image.width for image in scaled) + gap * (len(scaled) - 1)
    out = Image(width, height, bytearray(bytes(background) * (width * height)))
    x = 0
    for image in scaled:
        for y in range(height):
            s = (y * width + x) * 4
            out.pixels[s:s + image.width * 4] = image.pixels[y * image.width * 4:(y + 1) * image.width * 4]
        x += image.width + gap
    return out


def crop(image, rect):
    x, y, w, h = rect
    out = Image(w, h)
    for row in range(h):
        s = ((y + row) * image.width + x) * 4
        out.pixels[row * w * 4:(row + 1) * w * 4] = image.pixels[s:s + w * 4]
    return out
