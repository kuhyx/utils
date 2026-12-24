"""Folding: what a page needs to draw is in the page, and it still runs in the same order."""

from __future__ import annotations

import os
from pathlib import Path

import pytest

from site_app import one_response

SHIM = '<script src="/apps/demo/_sandbox.js"></script>'


def fold(root: Path, page: str, **files: str) -> str:
    (root / "_sandbox.js").write_text("// why it exists\nwindow.boxed = 1;\n")
    (root / "index.html").write_text(page)
    for name, text in files.items():
        path = root / name.replace("__", "/").replace("_js", ".js").replace("_css", ".css").replace("_svg", ".svg")
        path.parent.mkdir(exist_ok=True)
        path.write_text(text)
    size = one_response.fold(root, "demo")["index.html"]
    text = (root / "index.html").read_text()
    assert size == one_response.packed(text) or " defer" in text
    return text


def test_the_page_holds_its_styles_scripts_and_imports(tmp_path: Path) -> None:
    page = fold(
        tmp_path,
        f'<head>{SHIM}<link rel="stylesheet" media="print" href="a.css"></head>'
        '<body><script type="module" src="one.js"></script><p>x</p>'
        '<script type="module" src="/apps/demo/two.js"></script></body>',
        a_css="p { color: #ff0000; }",
        one_js='import { n } from "./lib.js"; console.log("one", n);',
        two_js='import { n } from "./lib.js"; console.log("two", n);',
        lib_js='export const n = Math.random(); console.log("lib");',
    )
    assert "src=" not in page and "<link" not in page
    assert '<style media="print">p{color:red}' in page
    assert "why it exists" not in page and "sourceURL=/apps/demo/_sandbox.js" in page
    assert page.count('"lib"') == 1  # shared by both modules, so it must run once
    assert page.index("<p>") < page.index('"lib"') < page.index('"one"') < page.index('"two"')
    assert not list(tmp_path.glob("tmp*"))


def test_code_cannot_close_its_own_script(tmp_path: Path) -> None:
    page = fold(tmp_path, f'<head>{SHIM}</head><script src="a.js"></script>', a_js='x = "</script><!--";')
    assert r'x = "<\/script><\!--";' in page


def test_an_async_script_goes_to_the_end(tmp_path: Path) -> None:
    page = fold(tmp_path, f'<head>{SHIM}<script src="a.js" async></script></head><body><p>x</p></body>', a_js="go()")
    assert page.endswith("<p>x</p><script>go()</script></body>")


def test_a_big_script_stays_a_link_and_does_not_block(tmp_path: Path) -> None:
    noise = f'"{os.urandom(20_000).hex()}"'
    text = f'<head>{SHIM}<link rel=stylesheet href=a.css><script src="big.js"></script></head>'
    page = fold(tmp_path, text, big_js=noise, a_css="p{color:red}")
    assert '<script defer src="big.js"></script>' in page and "<style>" in page
    needed = fold(tmp_path, text + "<script>useBig()</script>", big_js=noise, a_css="p{color:red}")
    assert '<script src="big.js"></script>' in needed


@pytest.mark.parametrize(
    ("tag", "name", "text"),
    [
        ('<script type="module" src="sub/a.js"></script>', "sub__a_js", "new Worker(new URL('w.js', import.meta.url))"),
        ('<link rel="stylesheet" href="sub/a.css">', "sub__a_css", "p { background: url(i.png) }"),
        ('<script src="a.js"></script><script>1</script>', "a_js", "document.currentScript.dataset"),
        ('<script type="module" src="a.js"></script>', "a_js", 'import "./gone.js";'),
        ('<script src="/apps/shared/a.js" async></script>', "a_js", "other()"),
        ('<script src="../a.js" async></script>', "a_js", "other()"),
    ],
)
def test_what_depends_on_its_own_address_stays_a_link(tmp_path: Path, tag: str, name: str, text: str) -> None:
    assert tag in fold(tmp_path, f"<head>{SHIM}</head>{tag}", **{name: text})


def test_the_base_address_counts(tmp_path: Path) -> None:
    (tmp_path / "404").mkdir()
    (tmp_path / "404/index.html").write_text('<head><base href="/apps/demo/"></head><script src="a.js"></script>')
    fold(tmp_path, "<head></head>", a_js="go()")
    assert "<script>go()</script>" in (tmp_path / "404/index.html").read_text()


def test_a_picture_goes_in_too(tmp_path: Path) -> None:
    page = fold(tmp_path, '<head></head><img alt="a" src="i.svg">', i_svg='<svg fill="#fff"></svg>')
    assert '<img alt="a" src="data:image/svg+xml,%3Csvg fill=%22%23fff%22%3E%3C/svg%3E">' in page
