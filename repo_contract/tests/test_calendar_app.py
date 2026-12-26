"""The gate: an app hands events to kuhy's own calendar app and to no other."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest

from repo_contract.calendar_app import problems
from repo_contract.launcher import ConfigError


def _repo(home: Path) -> Path:
    subprocess.run(["git", "init", "-q", str(home)], check=True)
    return home


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    return _repo(tmp_path / "some-app")


def _put(repo: Path, name: str, text: str) -> None:
    (repo / name).parent.mkdir(parents=True, exist_ok=True)
    (repo / name).write_text(text)
    subprocess.run(["git", "-C", str(repo), "add", "-f", name], check=True)


@pytest.mark.parametrize(
    ("name", "text"),
    [
        ("lib/a.dart", "Uri.https('calendar.google.com', '/calendar/render')"),
        ("lib/a.dart", "'https://calendar.google.com/calendar/render?action=TEMPLATE'"),
        ("web/a.ts", '"https://calendar.google.com/calendar/u/0/r/eventedit"'),
        ("app/A.kt", "import android.provider.CalendarContract"),
        ("app/A.java", 'intent.setPackage("com.google.android.calendar");'),
        ("pubspec.yaml", "dependencies:\n  add_2_calendar: 3.0.1\n"),
        ("app/pubspec.yaml", "dependencies:\n  device_calendar: 4.3.3\n"),
    ],
)
def test_another_calendar_is_a_problem(repo: Path, name: str, text: str) -> None:
    _put(repo, name, text)
    (found,) = problems(repo)
    assert found.startswith(f"{name}: ")
    assert "calendar_handoff" in found


@pytest.mark.parametrize(
    ("name", "text"),
    [
        ("lib/a.dart", "import 'package:calendar_handoff/calendar_handoff.dart';"),
        ("lib/a.dart", "'https://calendar.google.com/calendar/ical/x/basic.ics'"),
        ("test/a_test.dart", "'https://calendar.google.com/calendar/render'"),
        ("app/src/test/kotlin/A.kt", "CalendarContract"),
        ("README.md", "It once used CalendarContract."),
    ],
)
def test_these_are_fine(repo: Path, name: str, text: str) -> None:
    _put(repo, name, text)
    assert problems(repo) == []


def test_a_file_that_is_gone_or_not_text_is_no_problem(repo: Path) -> None:
    _put(repo, "lib/a.dart", "CalendarContract")
    (repo / "lib/a.dart").unlink()
    _put(repo, "lib/b.dart", "")
    (repo / "lib/b.dart").write_bytes(b"\xff\xfe")
    assert problems(repo) == []


def test_the_calendar_app_itself_is_exempt(tmp_path: Path) -> None:
    home = _repo(tmp_path / "google-calendar-client")
    _put(home, "lib/a.dart", "'https://calendar.google.com/calendar/render'")
    assert problems(home) == []


def test_a_reason_turns_it_off(repo: Path) -> None:
    _put(repo, "app/A.kt", "CalendarContract")
    _put(repo, "repo-contract.toml", '[calendar]\nskip = "takes out old events"\n')
    assert problems(repo) == []


def test_no_reason_does_not(repo: Path) -> None:
    _put(repo, "repo-contract.toml", '[calendar]\nskip = ""\n')
    with pytest.raises(ConfigError, match="calendar"):
        problems(repo)
