"""Download a remote markdown image for prettyview.vim.

Usage: fetch_image.py URL OUT
Saves the response body to OUT.  Only http and https, at most 10 MB, 10 second
timeout.  Exits non-zero with a message on stderr when the download fails.
"""
import sys
import urllib.request

MAX_BYTES = 10 * 1024 * 1024


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    url, out = argv[1], argv[2]
    if not url.lower().startswith(("http://", "https://")):
        sys.stderr.write("prettyview: not an http(s) url: %s\n" % url)
        return 2
    req = urllib.request.Request(url, headers={"User-Agent": "prettyview.vim"})
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = resp.read(MAX_BYTES + 1)
    except Exception as e:
        sys.stderr.write("prettyview: cannot download %s: %s\n" % (url, e))
        return 5
    if len(data) > MAX_BYTES:
        sys.stderr.write("prettyview: %s is over 10 MB, skipped\n" % url)
        return 6
    with open(out, "wb") as f:
        f.write(data)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
