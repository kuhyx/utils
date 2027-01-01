# Copyright (c) 2026 Krzysztof Rudnicki
"""The Python twin for ``twin_test.dart``: one command line for each JSON line."""

from __future__ import annotations

import io
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).parents[2]))

from devstats.cli import main

for line in sys.stdin:
    argv, now, doc = json.loads(line)
    out, err = io.StringIO(), io.StringIO()
    # argparse writes to the streams of the process.
    real = sys.stdout, sys.stderr
    sys.stdout, sys.stderr = out, err
    try:
        code = main(argv, now=now, out=out, err=err, doc_path=Path(doc))
    except SystemExit as end:
        code = end.code
    finally:
        sys.stdout, sys.stderr = real
    print(json.dumps([code, out.getvalue(), err.getvalue()]), flush=True)
