"""The looping samples of the tooltip are the same in Flutter and on the web."""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def test_same_table():
    dart = (ROOT / "design_system/lib/src/app_demo_table.dart").read_text()
    web = (ROOT / "web_ui/src/tip-demos.ts").read_text()
    in_dart = json.loads(dart.split("'''")[1])
    in_web = json.loads(web.split("/* table */")[1].split("/* end */")[0])
    assert in_dart == in_web
    names = re.search(r"enum AppDemo \{(.*?)\n\}", (ROOT / "design_system/lib/src/app_demo.dart").read_text(), re.DOTALL)
    assert re.findall(r"^  (\w+),$", names[1], re.MULTILINE) == list(in_dart["samples"])
