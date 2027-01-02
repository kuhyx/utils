"""What a web page may not draw by itself."""

from __future__ import annotations

import pytest

from repo_contract.component_css import companions, css_looks, page_looks


@pytest.mark.parametrize(
    "rule",
    [
        "button { color: red }",
        ".bar input { border: 0 }",
        ".a, .chip.on:hover { background: red }",
        ".btn-primary { font-size: 1rem }",
        ".mine { border-radius: 4px; background: red }",
        ".mine { border-top-left-radius: 4px; border: 1px solid red }",
        ".mine { cursor: pointer }",
        ".mine { box-shadow: 0 1px 2px red }",
        ".row:has(.chip, .pill) .btn { color: red }",
    ],
)
def test_a_look_in_css_is_found(rule: str) -> None:
    assert len(css_looks(rule)) == 1
    assert css_looks(f"/* {rule} */") == []


@pytest.mark.parametrize(
    "rule",
    [
        ".bar button { margin-left: auto; width: 9rem }",
        ".chip-row { background: red }",
        "button .icon { color: red }",
        ".buttons { color: red }",
        ".mine { border-radius: 0; background: red }",
        ".mine { border-radius: 4px; background: none }",
        ".mine { box-shadow: none }",
    ],
)
def test_placing_a_part_passes(rule: str) -> None:
    assert css_looks(rule) == []


def test_a_comma_in_nested_brackets_does_not_split_a_selector() -> None:
    rule = ":is(.a, .b:has(.c), .mark) > .d { cursor: pointer }\n.e, .f .btn { color: red }"
    assert css_looks(rule) == [
        (1, "`:is(.a, .b:has(.c), .mark) > .d` is a homemade button (.tap, <button>)"),
        (2, "`.f .btn` restyles a shared part"),
    ]
    assert css_looks(".list:is(.a, button:has(.c)) .d { color: red }") == []


def test_css_lines_count_through_comments() -> None:
    assert css_looks("/* a\nb */\n\nselect {\n  color: red;\n}") == [
        (4, "`select` restyles a shared part")
    ]


def test_a_class_beside_a_shared_part_may_not_draw() -> None:
    page = '<button class="btn save is-on">a</button><p class="text">b</p><Row className={cx("card", "wide")} />'
    assert companions(page) == {"save"}
    assert companions('<div class="card wide">') == {"wide"}
    beside = frozenset({"save"})
    assert css_looks(".save { color: red }", beside) == [
        (1, "`.save` restyles a shared part")
    ]
    assert css_looks(".save { margin: 0 }", beside) == []
    assert css_looks(".save { color: red }") == []


def test_a_page_is_read_in_its_style_block_and_its_style_attributes() -> None:
    page = "<p>button { color: red }</p>\n<style lang='x'>\nbutton { color: red }\n</style>"
    assert page_looks(page) == [(3, "`button` restyles a shared part")]
    assert (
        page_looks("<script>const a = `<style>button { color: red }</style>`</script>")
        == []
    )
    assert page_looks('\n<div class="card" style="color: red">') == [
        (2, "style on <div> restyles a shared part")
    ]
    assert page_looks('<div style="cursor: pointer">') == [
        (1, "style on <div> is a homemade button (.tap, <button>)")
    ]
    assert (
        page_looks('<div class="card" style="margin: 0"><p style="color: red">') == []
    )


@pytest.mark.parametrize(
    "page",
    [
        '<a class="btn get" href="/cv.pdf" aria-label="Get"><Icon name="get" /></a>',
        '<button class="btn-primary" type="submit">\n  <svg class="icon"><use href="#a"/></svg>\n</button>',
        "<button onclick={() => go(1)}><SaveIcon /></button>",
    ],
)
def test_a_button_with_only_an_icon_is_the_icon_button(page: str) -> None:
    assert page_looks(f"\n{page}") == [
        (2, f"<{page[1:].split()[0]}> with only an icon (.icon-btn)")
    ]


@pytest.mark.parametrize(
    "page",
    [
        '<button class="icon-btn" aria-label="Get"><Icon name="get" /></button>',
        '<button class="icon-btn btn-primary" aria-label="Delete"><svg></svg></button>',
        '<button class="btn"><Icon name="get" /> Get</button>',
        '<button class="card"><svg></svg></button>',
        '<a href="/"><Icon name="home" /></a>',
        '<a class="btn">Get</a><p><Icon name="get" /></p>',
    ],
)
def test_other_icons_pass(page: str) -> None:
    assert page_looks(page) == []


@pytest.mark.parametrize(
    "page",
    [
        '<label><input type="radio" name="a" /> One</label>',
        "<label class='chip'>One</label><Row><br><input name={a} type='radio' checked={a > 1}></Row>",
        '<div class="segmented"><b>a</b></div><input type={"radio"}>',
    ],
)
def test_a_radio_on_show_is_found(page: str) -> None:
    assert page_looks(f"\n{page}") == [
        (2, 'a radio (<input type="checkbox">, .chip, .segmented)')
    ]


@pytest.mark.parametrize(
    "page",
    [
        '<label class="chip"><input type="radio" name="a"> One</label>',
        '<div class="segmented wide"><label><input type="radio" name="a"> One</label></div>',
        '<label><input type="checkbox" name="radio"> One</label>',
        '<!-- <input type="radio"> --></p>',
    ],
)
def test_a_radio_that_nobody_sees_passes(page: str) -> None:
    assert page_looks(page) == []


@pytest.mark.parametrize("page", ['<div class="banner is-warning">Offline</div>', "<p id='a' className={'wide banner'}>Offline</p>"])
def test_a_banner_is_found(page: str) -> None:
    assert [kind for _, kind in page_looks(page)] == [f"a banner on <{page[1:].split()[0]}> (.card with a .list-row, .toast)"]


def test_a_top_bar_is_found() -> None:
    page = '<header class="top-bar"><h1>Books</h1></header>'
    assert [kind for _, kind in page_looks(page)] == ["a top-bar on <header> (.page-actions, .tabs)"]
    assert page_looks('<div class="page-actions"><button class="icon-btn" aria-label="Add">+</button></div>') == []


@pytest.mark.parametrize("role", ['role="switch"', "role={'switch'}"])
def test_a_switch_is_found(role: str) -> None:
    page = f'<label><input type="checkbox" {role}> On</label>'
    assert [kind for _, kind in page_looks(page)] == ["a switch on <input> (a checkbox without role)"]


def test_a_row_that_warns_passes() -> None:
    assert page_looks('<div class="card"><div class="list-row is-warning" role="status">Offline</div></div>') == []
