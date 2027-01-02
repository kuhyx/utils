"""one_word: which texts of a repo say more than one word."""

from __future__ import annotations

import subprocess
from pathlib import Path

import pytest

from repo_contract import one_word
from repo_contract.one_word_count import too_long, words
from repo_contract.tests.conftest import write

FLUTTER = "import 'package:flutter/material.dart';\n"


def _long(name: str, src: str, own: frozenset[str] = frozenset()) -> list[str]:
    return sorted(" ".join(hit.text.split()) for hit in one_word.judge(name, src, own))


@pytest.mark.parametrize("text", ["Save", "12 kcal", "3 / 10 min", "Save…", "⏎ Enter", "\x00 left", "lib/a.dart Open", "5 GB free"])
def test_one_word_with_numbers_units_and_live_data_is_fine(text: str) -> None:
    assert not too_long(text)


def test_two_words_are_too_many_but_the_apps_name_is_none() -> None:
    assert words("Save the file") == ["Save", "the", "file"]
    assert too_long("Sign in")
    assert not too_long("Open Token Lens", frozenset({"Token Lens"}))


def test_a_flutter_screen() -> None:
    src = FLUTTER + """
      // a comment with words
      Text('Two words'), Text('One'), Text(a ? 'Yes it is' : 'No'), MyRow('Own helper', x),
      IconButton(tooltip: 'Delete it all', onPressed: () => log('not on screen')),
      Semantics(label: 'spoken by a reader'), throw StateError('not on screen'),
      Text('in two '
          'halves'), Text('${n} left'), Text('$n of $m'), Image.asset('assets/a b.png', semanticLabel: 'a b'),
      const Logo({this.semanticLabel = 'a b'}),
      const {'a key': 'One'}, const ['Tab one', 'Two'], TextStyle(fontFamily: 'DejaVu Sans'),
    """
    assert _long("lib/a.dart", src) == sorted(
        ["Two words", "Yes it is", "Own helper", "Delete it all", "in two halves", "Tab one"]
    )


def test_dart_texts_that_only_the_code_reads() -> None:
    src = FLUTTER + """
      TextStyle(
        // Else the arrows are emoji.
        fontFamilyFallback: const ['DejaVu Sans', 'Noto Color Emoji']),
      BuildOp(debugLabel: 'mail table'), _source = 'food bank',
      client.putFileText(path, body, message: 'sync: a new batch'),
      logs.warning('bad', {'detail': 'bad escape'}), throw ArgumentError.value(id, 'id', 'not a series id'),
      MyRow({'detail': 'still shown here'}),
      final agent = 'Mozilla/5.0 (X11; Linux) Gecko like', final cookie = '$c; Path=/; Max-Age=3; Secure and more',
      String toString() => 'Health(rank: $rank, verdict: $verdict, and more)',
    """
    assert _long("lib/a.dart", src) == ["still shown here"]


def test_both_halves_of_a_log_text_stay_unseen() -> None:
    assert _long("lib/model.dart", "{ // why\n const message =\n 'the first half '\n 'and the second'; log(message); }") == []


def test_names_beside_their_live_values() -> None:
    row = "const a = <div><span>Shares</span><span>{qty(n)}</span>\n<span>Cash</span><span className={c(m)}>{px(m)}/q</span></div>;"
    assert _long("a.tsx", row) == []
    assert _long("a.tsx", "const a = <p><span>Read</span> <span>this</span></p>;") == ["Read this"]


def test_a_regex_in_a_component_is_no_text() -> None:
    assert _long("a.tsx", 'const a = b.map((l) => l.replace(/^>\\s?/, "")).join(" "); const c = <p>Two words</p>;') == ["Two words"]


def test_dart_without_a_screen_counts_only_what_is_named_as_shown() -> None:
    src = "final a = 'some words here'; const b = Step(title: 'Do the thing', id: 'a b');"
    assert _long("lib/model.dart", src) == ["Do the thing"]


def test_android() -> None:
    kotlin = '.setContentTitle("Lock is on").setContentText("on")\nLog.d("a tag", "a line")'
    assert _long("app/src/main/java/A.kt", kotlin) == ["Lock is on"]
    xml = '<string name="app_name">My App</string><string name="go">Go to\n work</string><string name="a11y_go">Go to work</string>'
    assert _long("app/src/main/res/values/strings.xml", xml) == ["Go to work", "My App"]
    assert _long("app/src/main/res/layout/a.xml", '<TextView android:text="Two words" android:hint="@string/x"/>') == ["Two words"]


def test_pages() -> None:
    html = """<title>Long page name</title><button title="Close the box" aria-label="Close the box">Close</button>
    <p>Read <b>this</b></p><p>One</p><script>el.textContent = 'All is done'; f('not shown')</script><!-- <p>a b</p> -->"""
    assert _long("index.html", html) == ["All is done", "Close the box", "Read this"]
    jsx = "const a = <p>{n} left over</p>; const b = <Row label='Two words' id='a b' />;"
    assert _long("a.tsx", jsx) == ["\x00 left over", "Two words"]
    script = "box.innerHTML = `<b>${x ? `<i>so it is</i>` : ''}</b><p>two words</p>`; throw new Error('not shown');"
    assert _long("a.js", script) == ["so it is", "two words"]
    astro = "---\nconst a = { title: 'Two words' };\n---\n<p>{a}</p>"
    assert _long("a.astro", astro) == ["Two words"]


def test_python_windows() -> None:
    src = '''"""A module doc."""
import tkinter as tk
def f():
    """A function doc."""
    tk.Label(root, text="Two words", font=("DejaVu Sans", 9)).pack()
    tk.Button(root, text="Go" if a else "Stop it now")
    log.info("not on screen")
    raise ValueError("not on screen")
subprocess.run(["notify-send", "-a", "a b", f"Lock {x} is on", "on"])
'''
    assert _long("a.py", src) == ["Lock \x00 is on", "Stop it now", "Two words"]
    assert _long("b.py", "def f():\n    '''A doc here.'''\n    print('a b')") == []
    assert _long("b.py", "def f(:") == []


def test_a_dart_log_line_is_not_shown() -> None:
    src = """void f() {
  SandboxLog.event('rest break end', {'sound': on});
  logMapWarning('map tiles failed to load ($error)');
  sessionLog('already finished today');
  sync(commitMessage: 'freedays: update pool');
  showToast('Two words');
}"""
    assert _long("a.dart", src) == ["Two words"]


def test_python_patterns_and_date_formats_are_not_shown() -> None:
    src = """import re, time, tkinter
RULES = re.compile(r"</a> two words <b>")
row(time.strftime("%m-%d %H:%M"))
"""
    assert _long("a.py", src) == []


def test_python_that_draws_nothing_reports_to_a_log() -> None:
    src = "import tkinter as tk\ndef why(root: tk.Misc):\n    return 'no live lock'\nenv.notify('Lock is back', 'It took long')\n"
    assert _long("a.py", src) == ["It took long", "Lock is back"]


def test_python_texts_for_an_exception_a_log_or_a_commit_are_not_shown() -> None:
    src = """import tkinter as tk
tk.Label(root, text="Go")
message = f"refusing to build {what}"
raise RuntimeError(message)
self._warn_once("no server here")
Codec(commit_message="app: update pool")
"""
    assert _long("a.py", src) == []


def test_tabs_and_statuses_side_by_side_are_not_one_sentence() -> None:
    assert _long("a.html", '<nav><a href="#">Files</a> <a href="#">Shared</a></nav>') == []
    dot = '<span><i class="dot is-success"></i> %s</span>'
    assert _long("a.html", f"<p>{dot % 'Done'}{dot % 'Due'}</p>") == []
    assert _long("a.html", "<p>Read <a href='#'>this</a></p><p><span>Two</span> <span>words</span></p>") == ["Read this", "Two words"]


def test_games_scripts_and_word_lists() -> None:
    assert _long("a.gd", 'label.text = "Two words" # a b\nprint("a b")') == ["Two words"]
    assert _long("a.tscn", 'text = "Two words"\nname = "a b"') == ["Two words"]
    assert _long("a.luau", 'gui.Text = "Two words"') == ["Two words"]
    assert _long("a.sh", "notify-send -a 'x' \"Two words\" \"$x on\"\necho 'a b'") == ["Two words"]
    assert _long("lib/l10n/app_en.arb", '{"@@locale":"en","a":"Two words","@a":{"description":"a b"},"n":"{x} left"}') == ["Two words"]
    assert _long("src/data.json", '{"a":"Two words"}') == []


def test_a_repo_reads_shown_files_and_leaves_named_content(repo: Path) -> None:
    write(repo, "lib/a.dart", FLUTTER + "Text('Two words');")
    write(repo, "test/a.dart", FLUTTER + "Text('Two words');")
    write(repo, "lib/lessons/b.dart", FLUTTER + "Text('Two words');")
    assert len(one_word.problems(repo)) == 2
    write(repo, "repo-contract.toml", '[one_word]\ncontent = ["lib/lessons/*"]\n')
    assert "needs a `reason`" in one_word.problems(repo)[0]
    write(repo, "repo-contract.toml", '[one_word]\ncontent = ["lib/lessons/*"]\nreason = "the lessons"\n')
    assert one_word.problems(repo) == [f"one word: lib/a.dart:2: Two words ({one_word.RULE})"]
    write(repo, "repo-contract.toml", '[one_word]\ncontent = ["lib/lessons/*"]\nreason = "x"\nnames = ["Two words"]\n')
    assert one_word.problems(repo) == []


def test_cli(repo: Path, capsys: pytest.CaptureFixture[str]) -> None:
    write(repo, "lib/a.dart", FLUTTER + "Text('Two words');")
    assert one_word.main(["--repo", str(repo)]) == 1
    assert capsys.readouterr().out == "lib/a.dart:2: Two words\n"
    assert one_word.main(["--repo", str(repo), "lib/none.dart"]) == 0
    assert one_word.main(["--repo", str(repo / "lib")]) == 2


def test_material_ui_is_a_screen_too() -> None:
    src = "import 'package:material_ui/material_ui.dart';\nfinal a = SectionHeader('Playing now');\n"
    assert [hit.text for hit in one_word.judge("a.dart", src, frozenset())] == ["Playing now"]


def test_a_typed_constant_named_hint_is_shown() -> None:
    assert one_word.judge("a.gd", 'const HINT := "Spacja: szarp, szybko!"\n', frozenset())
    assert one_word.judge("a.gd", 'const PANEL_FOOTER: String = "wybierz i zamknij"\n', frozenset())
    assert not one_word.judge("a.gd", 'const LOG_LINE := "wrote the file"\n', frozenset())


def test_a_label_only_a_screen_reader_says_is_not_shown() -> None:
    head = "import 'package:design_system/design_system.dart';\n"
    assert not one_word.judge("a.dart", head + "final a = AppTap(label: 'Show the controls', onTap: go);\n", frozenset())
    assert not one_word.judge("a.dart", head + "final a = Semantics(label: widget.spoken, child: b);\n", frozenset())
    assert one_word.judge("a.dart", head + "final a = AppTip(word: spoken, child: b);\n", frozenset())
    assert one_word.judge("a.dart", head + "final a = Text(widget.spoken);\n", frozenset())
    row = "final a = AppDayCell('', label: ['Row $r, tile $t', if (far) 'out of reach'].join(', '));\n"
    assert not one_word.judge("a.dart", head + row, frozenset())
    assert one_word.judge("a.dart", head + "final a = AppPill(label: 'Out of reach');\n", frozenset())
    assert not one_word.judge("a.dart", head + "final a = GlyphChip(spoken: 'Has an alternative');\n", frozenset())
    assert one_word.judge("a.dart", head + "final a = AppButton(label: 'Show the controls', onTap: go);\n", frozenset())


def test_the_arms_of_a_switch_belong_to_the_argument_it_stands_in() -> None:
    head = "import 'package:design_system/design_system.dart';\n"
    arms = "switch (state.of(a, b)) { On() => 'The scan is on', Off(:final why) => 'No scan now' }"
    assert not one_word.judge("a.dart", head + f"final a = GlyphChip(icon: x, spoken: {arms}, onTap: go);\n", frozenset())
    assert len(one_word.judge("a.dart", head + f"final a = GlyphChip(icon: x, word: {arms}, onTap: go);\n", frozenset())) == 2
    assert not one_word.judge("a.dart", head + f"void a() {{ log({arms}); }}\n", frozenset())
    kotlin = 'import androidx.compose.ui.Modifier\nval a = Icon(contentDescription = when (on) { true -> "The scan is on" })\n'
    assert not one_word.judge("a.kt", kotlin, frozenset())


def test_keys_conditions_fonts_and_scripts_are_not_shown() -> None:
    head = "import 'package:flutter/material.dart';\n"
    assert not one_word.judge("a.dart", head + "void a() { if (pressed == (mac ? 'Mod Shift U' : 'Alt U')) { go(); } }\n", frozenset())
    assert not one_word.judge("a.dart", head + "final a = TextStyle(fontFamilyFallback: ['Courier New', 'Courier']);\n", frozenset())
    assert not one_word.judge("a.dart", head + "const shut = '(() => { const panel = 1; if (panel) panel.close(); })()';\n", frozenset())
    assert one_word.judge("a.dart", head + "final a = Text(mac ? 'Press the key' : 'Key');\n", frozenset())
    assert not one_word.judge("a.py", "import tkinter\ntime = time.removesuffix(' in all')\n", frozenset())
    kotlin = 'import androidx.compose.ui.Modifier\nval a = Text(when (s) {\n "on hold" -> "Hold"\n "in a call" -> "Call"\n else -> "On the line" })\n'
    assert [hit.text for hit in one_word.judge("a.kt", kotlin, frozenset())] == ["On the line"]


def test_an_element_only_a_screen_reader_says_is_not_shown() -> None:
    page = '<main><p class="note sr-only">\n The things I build </p><p><i class="x"></i><span class="sr-only">No posts yet.</span></p></main>'
    assert not one_word.judge("a.html", page, frozenset())
    assert one_word.judge("a.html", page.replace("sr-only", "small"), frozenset())
    assert not one_word.judge("a.astro", '<div>{"href" in removal ? <p><a href={x}>{y}</a></p> : (<p>{z}</p>)}</div>\n', frozenset())


def test_an_option_of_a_tk_table_and_a_guard_of_the_tests_are_not_shown() -> None:
    head = "import tkinter as tk\nfrom tkinter import ttk\nb = tk.Label(root)\n"
    assert not one_word.judge("a.py", head + 'a = ttk.Treeview(root, show="tree headings")\n', frozenset())
    assert not one_word.judge("a.py", head + 'assert_not_under_pytest("the guard lock")\n', frozenset())
    assert not one_word.judge("a.py", head + 'state.watch.why = "a higher lock is up"\n', frozenset())
    assert one_word.judge("a.py", head + 'state.banner = "a higher lock is up"\n', frozenset())


def test_a_command_he_types_can_be_named_in_the_settings() -> None:
    src = "import 'package:flutter/material.dart';\nconst reviewCommand = 'my-tool review';\nfinal a = Text('my-tool review');\n"
    assert one_word.judge("a.dart", src, frozenset())
    assert not one_word.judge("a.dart", src, frozenset({"my-tool review"}))


def test_a_message_between_the_parts_of_a_program_is_not_shown() -> None:
    assert _long("web/w.js", 'postMessage(JSON.stringify({ op: "error", message: "worker not booted" }));\n') == []


def test_a_repo_without_github_is_called_by_its_folder_and_a_strangers_repo_is_not_judged(repo: Path) -> None:
    write(repo, "app/lib/main.dart", FLUTTER + "Text('Two words');\n")
    subprocess.run(["git", "-C", str(repo), "add", "-A"], check=True)
    assert one_word._called(repo) == repo.name
    assert one_word.problems(repo)
    subprocess.run(["git", "-C", str(repo), "remote", "add", "origin", "https://github.com/someone/else.git"], check=True)
    assert one_word.problems(repo) == []
    subprocess.run(["git", "-C", str(repo), "remote", "set-url", "origin", "https://github.com/kuhyx/mine.git"], check=True)
    assert one_word.problems(repo)
