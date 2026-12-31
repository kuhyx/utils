# Each part has one look

We draw each part in one way. You write the name from this list. The part then has the right look.

| Control | Look | Flutter | Web |
| --- | --- | --- | --- |
| Button: main action | gold fill, ink label, 32 px high, 14 px label, 8 px corner | `FilledButton` | `.btn-primary` |
| Button (other action) | surface fill with a line | `OutlinedButton` | `<button>`; a link: `.btn` |
| Button (quiet action: Cancel, Undo) | gold label, no fill | `TextButton` | `.btn-quiet` |
| Button (dangerous action) | danger fill, ink label | `FilledButton(style: AppButton.filled(AppButtonTone.danger))` | `.btn-danger` |
| Button (icon alone) | 48 px square, muted icon | `IconButton` with a tooltip | `.icon-btn` with `aria-label` |
| Button (icon that is on) | gold fill, ink icon | `IconButton.filled` | `.icon-btn` + `aria-pressed="true"` |
| Button (icon alone, main or dangerous action) | the same square, in the fill of that button | `IconButton.filled(style: AppButton.filled(tone))` | `.icon-btn.btn-primary`, `.icon-btn.btn-danger` |
| Button (icon on a photo) | dark scrim, light icon | `AppButton.filled(AppButtonTone.onImage)` | add `.on-image` |
| Button (floating) | 56 px, gold or a tone, 16 px corner; one per screen | `FloatingActionButton`, `AppButton.floating(tone:)` | `.fab` |
| Card | one fill step, 12 px corner, no line, no shadow | `AppCard(onTap:, selected:)` | `.card` |
| Row in a list | 56 px, 16 px sides; picked = gold fill | `ListTile` | `.list-row` |
| Chip (filter, choice) | 32 px, 8 px corner; on = gold fill | `FilterChip`, `ChoiceChip`, `ActionChip` | `.chip` + `aria-pressed` |
| Status or count beside a thing | 16 % wash of the tone, normal text | `AppPill(label, tone:, icon:)`, `AppPill.icon(icon, label:)` | `.pill` + `.is-success` … |
| Unread count on an icon | danger dot with ink digits | `Badge` | `.badge` |
| One of 2 to 4 | segments, on = gold fill | `SegmentedButton` | `.segmented` |
| One of many | a plain button with an arrow; a form puts its name above it | `AppMenuField(tooltip:, showsLabel:)` | `<select>` |
| Text field | 48 px, 8 px corner, raised fill with a line | `TextField` | `<input>`, `.field` around it |
| On or off; a tick in a list; one of a few | 20 px box, on = gold with an ink tick | `Checkbox`, `CheckboxListTile` | `<input type="checkbox">` |
| Face or first letter of a person | circle | `CircleAvatar` | none |
| Slider: number on a line | 4 px track, 20 px gold thumb | `Slider` | `<input type="range">` |
| Progress | 4 px bar; beneath it the step, how many there are, and the times | `AppProgress(steps:, at:)` | `<app-progress steps="" at="">` |
| Progress (in a button or a row) | the same bar, 24 px wide | `AppProgress.small()` | `<progress class="is-small">` |
| Progress (a part of a whole) | the same gold bar, with no time | `LinearProgressIndicator(value:)` | `<progress value="" max="">` |
| Table | muted 14 px heads, one line under each row | `DataTable` | `<table>` |
| Dialog | 16 px corner, no shadow; quiet way out first, action last | `AlertDialog`, `confirmDestructive()` | `<dialog>` + `.actions` |
| Sheet | 16 px top corners, drag handle | `showModalBottomSheet` | `<dialog class="sheet">` |
| Menu | raised fill with a line, 48 px items | `PopupMenuButton`, `MenuAnchor` | `.menu` |
| Message that leaves | floating | `showToast()`, `showError()`, `showMark()` for an icon | `.toast` |
| Page | no top bar; its icon buttons lie in the bottom corner | `AppPage(name:, actions:)` | `.page-actions` |
| Bottom bar | 80 px, gold behind the current icon | `NavigationBar` | `.bottom-bar` + `aria-current` |
| Places on a wide window | tabs with icons over the page | `AppPage(tabs: AppPlaces())` | `.tabs` |
| Tabs | 48 px, gold line under the current one | `TabBar` | `.tabs` + `aria-selected` |
| Content that takes a tap (a tile, a line, a map key) | no box of its own, 8 px corner on the press | `AppTap(onTap:, label:)`; `onLongPress` alone leaves the tap to the page | `.tap`, also on a `<tr>` |
| Photo, cover, thumbnail | 8 px corner; picked = gold line | `AppPhoto(onTap:, selected:)` | `.photo` |
| Photo over the whole screen | dark in both themes | `showPhoto()` | `<dialog class="viewer">` |
| Part that folds | 48 px head | `ExpansionTile` | `<details>` |
| Strip from edge to edge | one fill step, no corner | `AppPanel` | `.panel` |
| Code, a log, a result set | raised fill, 8 px corner, monospace | `AppWell`, `AppWell.code()` | `<pre>`, `.well`, `.mono` |
| Quote | 3 px line at the start, gold or the colour of the category | `AppQuote(tone:, color:)` | `<blockquote>`, `.quote`, `.card.has-tone` |
| Dot | 8 px | `AppDot(tone:, color:, hollow:)` | `.dot` + `.is-hollow` |
| Dots of a few pages or steps | gold = on | `AppPageDots(upTo:)` | none |
| Pin on a map | 2 px line, digits or an icon | `AppPin(color:)` | none |
| Day of a calendar, tile of a wall or a floor | colour of the day; picked = gold; a tile has a line | `AppDayCell` | none |
| Key of a pad | floating button that fills its cell; the last key is gold | `AppButton.floating(sign:, quiet:)` | none |
| Chat message | gold = mine, 16 px corner | `AppBubble(mine:)` | none |
| Tooltip | raised fill with a line, 14 px text | `Tooltip` | `.tooltip` |
| Nothing here yet | muted text in the middle | `EmptyState` | `.empty` |
| Table that sorts, sticks, picks | arrow in the head; picked = gold row | `DataTable` | `aria-sort`, `.sticky-head`, `aria-selected` |

## You can not use a `Radio`

You use a `Checkbox` for one of a few.
One box has the tick.
You tap a new box, and the tick moves.
You can also use a `SegmentedButton`, a `ChoiceChip` or an `AppMenuField`.
The check finds a `Radio` and stops you.
It also finds a ring that looks like one.

## You can not use a `Switch`

You use a `Checkbox` or a `CheckboxListTile`.
The check finds a `Switch` and stops you.

## You can not draw a ring

You use `AppProgress`.
You give it the names of the steps when you know them.
It counts the time.

## You can not give a bar a `color:`

You put an `AppDot` next to the name.
It has the `color:` of the group.
The bar stays gold.

## You do not use a `MaterialBanner`

You put text that stays in an `AppCard` with a `ListTile`.
The `Icon` shows the tone.
You use `.card` and `.list-row.is-warning` on the web.
You use `showToast()` for text that leaves.
You use `errorText:` for a wrong field.

## You do not hold a button

You use `confirmDestructive(wait:)` when a wrong tap can do harm.
It shows a bar.
You can tap the button when the bar is full.

## You draw no top bar

You use `AppPage`.
A bar takes `56 px` from each page.
No one sees the `name:`.
You put a score or a count in the `body:`.
You put a button next to its part.
You use `actions:` for a button of the whole page.
You add `AppPage.room` to the `padding:` of a list below them.

## You draw no side bar

You use a `NavigationBar` on a phone.
You use `AppPlaces` in a wide window, as the `tabs:` of an `AppPage`.

## You draw no `child:` for a `PopupMenuButton`

You use `AppMenuField` when the button shows the choice.
You use `icon:` when the button shows no text.

## Keys show a gold ring

The part you reach with keys gets a gold ring.
The ring is `2 px` wide and sits `1 px` out.
Each `Button` draws it, and so does each `Chip`.
A `Checkbox` and `AppCard(onTap:)` draw it too.
Touch does not show it.
You can drop a ring of your own.
These draw no ring: `ListTile`, `Slider` and `TabBar`.
`SegmentedButton`, `PopupMenuButton` and `NavigationBar` draw no ring too.

## You can use this

| In the code now | Use |
| --- | --- |
| `Container` with a fill and a corner | `AppCard`, or `AppPill` for a small label |
| `InkWell` or `GestureDetector` around such a box | `AppCard(onTap:)`, `ListTile` or a button |
| `styleFrom`, `ButtonStyle`, `shape:`, `elevation:`, a local fill | nothing: the theme has it |
| a CSS rule with a colour, corner, height, font or shadow for a part | nothing: `components.css` has it |
| a CSS rule that only places a part (margin, grid, width) | keep it |

## You can set the `color:` of some parts

A chart, a map line or a group can have its own `color:`.
You set it on `AppPill`, `AppDot`, `AppQuote`, `AppPin` or `AppDayCell`.
You use `--tone` and `.has-tone` on the web.
A client can set the shared names in `:root`.
You can draw a chart or a game board with `CustomPaint` or `<canvas>`.

## No app has a look of its own

`repo_contract/component_styles.py` holds the check.
It reads the code of each app at each commit.
You can not turn it off.
You must first add a new part to the shared code.
