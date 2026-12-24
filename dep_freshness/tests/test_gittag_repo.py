"""A Dart package pinned by git tag is looked up in its own repo (macro-cam's patched llama_cpp_dart)."""

from __future__ import annotations

import pytest

from dep_freshness.parsers import pubspec
from dep_freshness.registries import gittag

_PUBSPEC = """\
name: app
dependencies:
  llama_cpp_dart:
    git:
      url: https://github.com/kuhyx/macro-cam
      ref: llama_cpp_dart-v0.9.0-dev.12
  design_system:
    git:
      url: https://github.com/kuhyx/utils
      ref: design_system-v1.2.0
      path: design_system
"""


def test_the_name_carries_the_repo_unless_it_is_utils(tmp_path):
    manifest = tmp_path / "pubspec.yaml"
    manifest.write_text(_PUBSPEC, encoding="utf-8")
    assert [(d.name, d.pinned) for d in pubspec.parse(manifest)] == [
        ("github.com/kuhyx/macro-cam:llama_cpp_dart", "0.9.0-dev.12"),
        ("design_system", "1.2.0"),
    ]


@pytest.mark.parametrize(
    ("tags", "expected"),
    [
        (["lib-v0.9.0-dev.11", "lib-v0.9.0-dev.12"], "0.9.0-dev.12"),
        (["lib-v0.8.0", "lib-v0.9.0-dev.12"], "0.8.0"),
        (["other-v1.0.0"], None),
    ],
)
def test_a_prerelease_tag_answers_only_without_a_stable_one(monkeypatch, tags, expected):
    lines = [f"abc\trefs/tags/{t}" for t in tags]
    monkeypatch.setattr(gittag, "ls_remote", lambda *_a: lines)
    assert gittag.latest("github.com/x/y:lib") == expected
