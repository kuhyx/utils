"""What a Flutter app may not draw by itself."""

from __future__ import annotations

import pytest

from repo_contract.component_dart import dart_looks


@pytest.mark.parametrize(
    "line",
    [
        "style: FilledButton.styleFrom(padding: x),",
        "final s = (on ? FilledButton.styleFrom : null)?.call();",
        "SizedBox(height: 72, child: FilledButton.icon(onPressed: f, label: x))",
        "SizedBox(width: w(1), height: 72, child: const OutlinedButton(onPressed: f))",
        "SizedBox.square(dimension: 64, child: IconButton(onPressed: f, icon: x))",
        "ConstrainedBox(constraints: const BoxConstraints(minHeight: 60), child: TextButton(onPressed: f))",
        "SizedBox(child: FilledButton(onPressed: f), height: 72)",
        "SizedBox(height: 72, child: Padding(padding: p(1), child: FilledButton(onPressed: f)))",
        "Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a(), FilledButton.icon(onPressed: f, label: x)])",
        "Row(children: [Expanded(child: IconButton(onPressed: f))], crossAxisAlignment: .stretch)",
        "final s = ButtonStyle(",
        "ElevatedButton(onPressed: f)",
        "const AppBanner('Offline')",
        "MaterialBanner(content: x, actions: y)",
        "AppButton.hold(label: 'Delete', onHeld: f)",
        "AppSlider(value: 0.5, onChanged: f)",
        "LinearProgressIndicator(value: 0.5, color: c)",
        "LinearProgressIndicator(valueColor: c)",
        "FilledButton.tonal(onPressed: f)",
        "border: OutlineInputBorder(),",
        "child: InkWell(onTap: f)",
        "child: DropdownButton<int?>(",
        "DropdownMenu<Map<int, String>>(",
        "FloatingActionButton.small(onPressed: f)",
        "decoration: const InputDecoration.collapsed(hintText: x),",
        "materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,",
        "ListTile(title: Text(a), dense: true)",
        "CheckboxListTile(value: v, onChanged: (v) { f(v); }, visualDensity: d)",
        "IconButton.filled(icon: Icon(a), iconSize: 40)",
        "ChoiceChip(label: Text(a), labelStyle: s)",
        "AppBar(title: x)",
        "SliverAppBar(floating: true)",
        "Scaffold(appBar: myBar(), body: x)",
        "AppCard(color: red, child: x)",
        "LinearProgressIndicator(minHeight: 8)",
        "InputDecoration(labelText: a, isDense: true)",
        "FloatingActionButton(mini: true)",
        "Card(child: x)",
        "Chip(label: x)",
        "messenger.showSnackBar(SnackBar(content: x))",
        "Dialog.fullscreen(child: x)",
        "decoration: const BoxDecoration(color: red),",
        "borderRadius: BorderRadius.circular(8),",
        "borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),",
        "const corner = Radius.circular(8);",
        "shape: RoundedRectangleBorder(side: s),",
        "Material(color: red, child: x)",
        "GestureDetector(onTap: f, child: x)",
        "theme: ThemeData.dark(),",
        "CardTheme(data: d, child: x)",
        "import 'package:flutter/cupertino.dart';",
        "Radio<int>(value: 1)",
        "RadioListTile<Map<int, String>>(value: v, title: t)",
        "RadioGroup<int>(groupValue: g, child: x)",
        "Switch.adaptive(value: on, onChanged: f)",
        "SwitchListTile(value: on, onChanged: f)",
        "AppKey(label: '7', onPressed: f)",
        "leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off),",
        "PopupMenuButton<String>(itemBuilder: b, child: Text(map))",
        "PopupMenuButton<Future<String> Function()>(itemBuilder: (_) => [f(a)], child: x)",
        "AppHoldButton(label: a, onHeld: f)",
        "AppFab(icon: i, label: a, onPressed: f)",
        "AppSliderMarks(marks: m, child: s)",
    ],
)
def test_a_local_look_in_dart_is_found(line: str) -> None:
    assert {number for number, _ in dart_looks(f"a\n{line}")} == {2}
    assert dart_looks(f"// {line}") == []


@pytest.mark.parametrize(
    "code",
    [
        "style: AppButton.filled(tone)\nFilledButton(onPressed: f)\nAppCard(",
        "AppMenuField<int>(items: [DropdownMenuItem<int>(value: 1), DropdownMenuItem(child: a)])",
        "Mine(dense: true)",
        "ListTile(title: Mine(dense: true, color: red))",
        "ListTile(\n  contentPadding: p,\n  trailing: Icon(a, color: red),\n)",
        "IconButton(onPressed: () {\n  f(iconSize: 1);\n})",
        "final Map<String, int> x = {a ? b : c};",
        "AppCard(child: Padding(padding: p))",
        "Material(type: MaterialType.transparency, child: x)",
        "GestureDetector(onTapUp: f, onPanUpdate: g, child: map)",
        "CustomPaint(painter: Chart())",
        "canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(2)), paint);",
        "path\n  ..moveTo(1, 2)\n  ..arcToPoint(const Offset(4, 5), radius: const Radius.circular(8));",
        "final radius = Radius.elliptical(next(), next());\npath.arcToPoint(end, radius: radius);",
        "canvas.drawRRect(ui.RRect.fromRectAndRadius(bar, const Radius.circular(2)), paint);",
        "pw.BoxDecoration(borderRadius: pw.BorderRadius.circular(4))",
        "SizedBox(width: double.infinity, child: FilledButton(onPressed: f, child: x))",
        "ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: FilledButton(onPressed: f))",
        "SizedBox(height: 8), Padding(padding: p, child: FilledButton(onPressed: f))",
        "SizedBox(height: 200, child: ListView(children: [FilledButton(onPressed: f)]))",
        "SizedBox(height: 56, child: Row(children: [Expanded(child: FilledButton(onPressed: f))]))",
        "Row(crossAxisAlignment: .stretch, children: [Center(child: FilledButton(onPressed: f))])",
        "Row(crossAxisAlignment: .stretch, children: [Column(children: [IconButton(onPressed: f)])])",
        "[FilledButton(onPressed: f)]",
        "Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FilledButton(onPressed: f)])",
        "Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Row(children: [FilledButton(onPressed: f)])])",
        "final theme = Theme.of(context);",
        "leading: const Icon(Icons.radio_button_unchecked),",
        "PopupMenuButton<String>(icon: i, itemBuilder: (_) => [PopupMenuItem(value: 'a', child: Text(a))])",
        "MenuAnchor(menuChildren: m, builder: (_, menu, _) => ActionChip(label: a, onPressed: menu.open))",
        "AppButton.floating(icon: i, label: a, onPressed: f)",
        "Slider(value: v, onChanged: f)",
        "LinearProgressIndicator(value: v)",
    ],
)
def test_a_shared_part_in_dart_passes(code: str) -> None:
    assert dart_looks(code) == []


def test_an_argument_on_its_own_line_is_found_there() -> None:
    assert dart_looks("ListTile(\n  onTap: () => f(a, [b]),\n  dense: true,\n)") == [
        (3, "`dense` of ListTile")
    ]
