#!/usr/bin/env python3
"""Maximum and mean relative luminance of a region of a screenshot."""
import subprocess
import sys

USAGE = "usage: luma.py <png> <x> <y> <w> <h>"


def main(argv):
    try:
        path = argv[0]
        x, y, w, h = map(int, argv[1:])
        if min(x, y) < 0 or min(w, h) <= 0:
            raise ValueError
    except (IndexError, ValueError):
        sys.exit(USAGE)

    run = subprocess.run(
        ["magick", path, "-crop", f"{w}x{h}+{x}+{y}", "+repage",
         "-alpha", "off", "-depth", "8", "rgb:-"],
        capture_output=True)
    rgb = run.stdout
    if run.returncode or len(rgb) != 3 * w * h:
        sys.exit(run.stderr.decode().strip() or "luma.py: region leaves the image")

    lin = [(v / 255) ** 2.2 for v in range(256)]
    lum = [0.2126 * lin[r] + 0.7152 * lin[g] + 0.0722 * lin[b]
           for r, g, b in zip(rgb[0::3], rgb[1::3], rgb[2::3])]
    print(f"max {max(lum):.4f}  mean {sum(lum) / len(lum):.4f}")


if __name__ == "__main__":
    main(sys.argv[1:])
