"""Render the stacks of each credit directory named on stdin, as JSON lines."""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "kuhy_credit"))

from generator import generate

for line in sys.stdin:
    try:
        answer = generate.render(Path(json.loads(line)))
    except (ValueError, KeyError):
        answer = None
    print(json.dumps(answer), flush=True)
