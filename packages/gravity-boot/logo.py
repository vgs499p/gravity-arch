"""logo.py LOGO.rgba FILE...: replace the 256 and 128 pixel logos inside m1n1. Nothing else changes, not even the size."""
import sys
TAG = b"STACKBOTm1n1_logo_256128"
logo = open(sys.argv[1], "rb").read(); assert len(logo) == 4 * (256 * 256 + 128 * 128)
for f in sys.argv[2:]:
    b = open(f, "rb").read()
    if b.count(TAG) != 1: sys.exit(f"{f}: m1n1's logo moved")
    i = b.index(TAG) + len(TAG); new = b[:i] + logo + b[i + len(logo):]
    assert len(new) == len(b); open(f, "wb").write(new)
