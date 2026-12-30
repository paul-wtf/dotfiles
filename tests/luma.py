#!/usr/bin/env python3
"""Maximum and mean relative luminance of a region of a screenshot.

Screenshots are sRGB-encoded even where Hyprland shows SDR with gamma 2.2, so
decoding the sRGB curve gives the light a shader's gamma 2.2 values stand for.
"""
import struct
import subprocess
import sys

USAGE = "usage: luma.py <png> <x> <y> <w> <h>"


def linear(v):
    c = v / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def main(argv):
    try:
        path = argv[0]
        x, y, w, h = map(int, argv[1:])
        if min(x, y) < 0 or min(w, h) <= 0:
            raise ValueError
    except (IndexError, ValueError):
        sys.exit(USAGE)

    try:
        with open(path, "rb") as f:
            png = f.read()
    except OSError as e:
        sys.exit(f"luma.py: {e}")
    if png[:8] != b"\x89PNG\r\n\x1a\n" or len(png) < 24:
        sys.exit(f"luma.py: not a PNG file: {path}")
    width, height = struct.unpack(">II", png[16:24])
    # magick clips a crop that leaves the image, down to one stray pixel.
    if x + w > width or y + h > height:
        sys.exit("luma.py: region leaves the image")

    # On stdin, because magick reads meaning into file names (xc:, [0]).
    run = subprocess.run(
        ["magick", "png:-", "-crop", f"{w}x{h}+{x}+{y}", "+repage",
         "-alpha", "off", "-depth", "8", "rgb:-"],
        input=png, capture_output=True)
    rgb = run.stdout
    if run.returncode or len(rgb) != 3 * w * h:
        sys.exit(run.stderr.decode().strip() or "luma.py: magick failed")

    lin = [linear(v) for v in range(256)]
    lum = [0.2126 * lin[r] + 0.7152 * lin[g] + 0.0722 * lin[b]
           for r, g, b in zip(rgb[0::3], rgb[1::3], rgb[2::3])]
    print(f"max {max(lum):.4f}  mean {sum(lum) / len(lum):.4f}")


if __name__ == "__main__":
    main(sys.argv[1:])
