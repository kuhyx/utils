"""Note what a prepared test compile was made with, so that seed.py knows which app can use it.

describe_seed.py <app> <log of `flutter test -v`> <seed folder>
"""

import json
import re
import sys
from pathlib import Path

app, log, seed = map(Path, sys.argv[1:])
config = json.loads((app / ".dart_tool/package_config.json").read_text())
packages = {}
for package in config["packages"]:
    if found := re.search(r"/hosted/[^/]+/[^/]+-(\d[^/]*)/?$", package["rootUri"]):
        packages[package["name"]] = found[1]
command = next(
    line
    for line in log.read_text().splitlines()
    if "frontend_server" in line and "--initialize-from-dill" in line
)
defines = [d for d in re.findall(r" -D(\S+)", command) if not d.startswith("dart.vm.")]
seed.joinpath("seed.json").write_text(
    json.dumps({"packages": packages, "defines": defines})
)
