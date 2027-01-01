# Copyright (c) 2026 Krzysztof Rudnicki
"""Exit 0 if the two PNG files show the same pixels; for ``twin_test.dart``."""

from __future__ import annotations

import sys

from PIL import Image, ImageChops

Image.MAX_IMAGE_PIXELS = None  # the contact sheet is large
one, two = (Image.open(path) for path in sys.argv[1:])
if one.mode != two.mode or one.size != two.size:
    sys.exit(f"{one.mode} {one.size}, {two.mode} {two.size}")
sys.exit(str(box) if (box := ImageChops.difference(one, two).getbbox()) else 0)
