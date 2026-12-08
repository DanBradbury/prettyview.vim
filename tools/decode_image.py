"""Decode an image into raw RGBA pixels for Vim's popup `image` option.

Vim does not decode image files itself; popups take raw RGB/RGBA bytes plus
the width and height.  Images are cropped, not scaled, so we size them here:
SCALE times their own size, shrunk to fit MAX_WIDTH x MAX_HEIGHT.

Usage: decode_image.py SRC MAX_WIDTH MAX_HEIGHT SCALE OUT [RESVG]
Writes width*height*4 bytes (straight, not premultiplied, alpha) to OUT and
prints "WIDTH HEIGHT" on stdout.  Exits non-zero with a message on stderr if
the image cannot be read.

Pillow cannot read SVG, so SVG files (by extension or content) are first
rasterized to PNG with resvg, the program named by RESVG, at SCALE so they
stay sharp.
"""
import os
import subprocess
import sys
import tempfile


def is_svg(path):
    if path.lower().endswith((".svg", ".svgz")):
        return True
    try:
        with open(path, "rb") as f:
            head = f.read(1024).lstrip(b"\xef\xbb\xbf \t\r\n").lower()
    except OSError:
        return False
    return head.startswith(b"<svg") or (head.startswith(b"<?xml") and b"<svg" in head)


def rasterize(src, resvg, scale):
    """SVG -> temporary PNG path, at `scale` times the SVG's own size."""
    if not resvg:
        raise RuntimeError("SVG needs resvg (https://github.com/linebender/resvg)")
    fd, png = tempfile.mkstemp(suffix=".png")
    os.close(fd)
    res = subprocess.run([resvg, "--zoom", repr(scale), src, png], capture_output=True, text=True, timeout=30)
    if res.returncode != 0:
        os.remove(png)
        raise RuntimeError("resvg failed: " + (res.stderr or res.stdout).strip())
    return png


def main(argv):
    if len(argv) not in (6, 7):
        sys.stderr.write(__doc__)
        return 2
    src, max_w, max_h, scale, out = argv[1], int(argv[2]), int(argv[3]), float(argv[4]), argv[5]
    resvg = argv[6] if len(argv) == 7 else ""
    try:
        from PIL import Image
    except ImportError:
        sys.stderr.write("prettyview: Pillow is not installed (pip install Pillow)\n")
        return 3
    png = None
    try:
        if is_svg(src):
            png = rasterize(src, resvg, scale)
            scale = 1.0
        with Image.open(png or src) as f:
            f.seek(0)  # first frame of animations
            im = f.convert("RGBA")
    except Exception as e:  # unreadable or unsupported
        sys.stderr.write("prettyview: cannot decode %s: %s\n" % (src, e))
        return 4
    finally:
        if png:
            try:
                os.remove(png)
            except OSError:
                pass
    fit = min(scale, max(1, max_w) / im.width, max(1, max_h) / im.height)
    if fit != 1:
        size = (max(1, round(im.width * fit)), max(1, round(im.height * fit)))
        im = im.resize(size, Image.LANCZOS)
    with open(out, "wb") as f:
        f.write(im.tobytes())
    sys.stdout.write("%d %d\n" % (im.width, im.height))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
