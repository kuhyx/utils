"""Give a Flutter project the prepared test compile that fits it, so its first test run is a warm one.

seed.py <project folder>...

The compiler looks for the result of the last run under a name made from the app's version and
Flutter's, and drops it whole if it holds a package the app has in another version or not at all.
"""

import hashlib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

SEEDS = Path.home() / ".flutter-setup/image/seeds"


def locked(project: Path) -> dict[str, str]:
    """The version of every package in the project's lockfile."""
    lock = (project / "pubspec.lock").read_text()
    return dict(
        re.findall(r'^  (\w+):\n(?:    .*\n)*?    version: "(.*)"$', lock, re.MULTILINE)
    )


def cache_name(project: Path, defines: list[str]) -> str:
    """The name under which this project's test compile looks for its last result."""
    version = re.search(
        r"^version:\s*[\"']?([^\s\"'+]+)(?:\+([^\s\"']+))?",
        (project / "pubspec.yaml").read_text(),
        re.MULTILINE,
    )
    name, number = version.groups() if version else (None, None)
    own = [f"FLUTTER_BUILD_NAME={name}"] if name else []
    own += [f"FLUTTER_BUILD_NUMBER={number}"] if number else []
    return (
        hashlib.md5(("flutter;" + "".join(own + defines)).encode()).hexdigest()
        + ".cache.dill.track.dill"
    )


def seed(project: Path) -> str:
    """Copy the biggest prepared compile that fits; say what happened."""
    if (project / "build/test_cache").exists():
        return "has its own"
    packages = locked(project)
    if "flutter_test" not in packages:
        return "no Flutter tests"
    fitting = []
    for file in SEEDS.glob("*/seed.json"):
        about = json.loads(file.read_text())
        if about["packages"].items() <= packages.items():
            fitting.append((len(about["packages"]), file.parent, about["defines"]))
    if not fitting:
        return "none fits"
    _, folder, defines = max(fitting)
    target = project / "build/test_cache/build" / cache_name(project, defines)
    target.parent.mkdir(parents=True)
    whole, patch = SEEDS / "whole.dill", folder / "test.patch"
    if patch.exists():
        subprocess.run(
            ["zstd", "-dq", "--long=31", f"--patch-from={whole}", patch, "-o", target],
            check=True,
        )
    else:
        shutil.copyfile(whole, target)
    return folder.name


for argument in sys.argv[1:]:
    print(f"prepared test compile for {argument}: {seed(Path(argument))}")
