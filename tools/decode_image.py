"""Decode an image into raw RGBA pixels for Vim's popup `image` option.

Vim does not decode image files itself; popups take raw RGB/RGBA bytes plus
the width and height.  Images are cropped, not scaled, so we shrink here.

Usage: decode_image.py SRC MAX_WIDTH MAX_HEIGHT OUT
Writes width*height*4 bytes (straight, not premultiplied, alpha) to OUT and
prints "WIDTH HEIGHT" on stdout.  Exits non-zero with a message on stderr if
the image cannot be read.
"""
import sys


def main(argv):
    if len(argv) != 5:
        sys.stderr.write(__doc__)
        return 2
    src, max_w, max_h, out = argv[1], int(argv[2]), int(argv[3]), argv[4]
    try:
        from PIL import Image
    except ImportError:
        sys.stderr.write("prettyview: Pillow is not installed (pip install Pillow)\n")
        return 3
    try:
        im = Image.open(src)
        im.seek(0)  # first frame of animations
        im = im.convert("RGBA")
    except Exception as e:  # unreadable or unsupported (e.g. SVG)
        sys.stderr.write("prettyview: cannot decode %s: %s\n" % (src, e))
        return 4
    im.thumbnail((max(1, max_w), max(1, max_h)), Image.LANCZOS)
    with open(out, "wb") as f:
        f.write(im.tobytes())
    sys.stdout.write("%d %d\n" % (im.width, im.height))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
